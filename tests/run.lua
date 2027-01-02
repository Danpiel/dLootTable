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
	-- (with a minimap button bar's library: the button registered with it)
	Mock.LibDBIcon()
end
-- the saved settings of 1.0 (in one run): the panel beside the map, on then, off after the update
local old = locale == "ruRU"
if old then
	dLootTableDB = { dock = true, tooltip = true, window = { point = "CENTER", x = 0, y = 0, w = 900, h = 600 } }
end
-- OpenMap showing the Deadmines in its own dungeon view (WoW Forever's case: { mapID, name, raid, min, max })
Mock.OpenMap({ 36, "The Deadmines", false, 17, 26 })

local ns = {}
Mock.ns = ns

local files = {}
for line in io.lines("dLootTable.toc") do
	line = line:gsub("\r$", "")
	if line ~= "" and not line:match("^#") then
		local path = line:gsub("\\", "/")
		if path:match("%.xml$") then
			-- (an embedded library's lib.xml: its scripts, in order; tests need the library in Libs/,
			-- a checkout of it or a junction to one, as the workflows and a local copy have it)
			local xml = assert(io.open(path, "rb"), "no " .. path .. ": check out the library there")
			local dir = path:match("^(.*/)") or ""
			for script in xml:read("*a"):gmatch('<Script file="([^"]+)"/>') do
				files[#files + 1] = dir .. script:gsub("\\", "/")
			end
			xml:close()
		else
			files[#files + 1] = path
		end
	end
end

for _, path in ipairs(files) do
	local chunk, err = loadfile(path)
	if not chunk then
		error("can't load " .. path .. ": " .. tostring(err))
	end
	-- (a quest that gives a recipe, out of the addon's own data until Professions.lua has run: a newer
	-- LibForeverProfessions knows quests Data/Quests.lua doesn't yet, and its record of them stands in)
	if path == "Professions.lua" then
		local lib = LibStub("LibForeverProfessions-1.0")
		QuestTest = {}
		for id, quest in pairs(lib.quests) do
			if ns.Quests[id] and quest.side and quest.level and quest.giver and id < (QuestTest.id or math.huge) then
				QuestTest.id, QuestTest.lib = id, quest
			end
		end
		QuestTest.own = ns.Quests[QuestTest.id]
		ns.Quests[QuestTest.id] = nil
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

do
	local quest, lib = ns.Quests[QuestTest.id], QuestTest.lib
	Check(quest and quest ~= QuestTest.own and quest.t == lib.title and quest.l == lib.level and quest.f == lib.side
		and quest.s[1] == lib.giver and ns.Views.OriginRef({ "q", QuestTest.id }) == lib.giver,
		"a quest only LibForeverProfessions knows, from its record: " .. QuestTest.id)
	ns.Quests[QuestTest.id] = QuestTest.own
end

-- Wrap the list widget to find every list made.
local lists = {}
local MakeList = ns.Widgets.List
ns.Widgets.List = function(parent)
	local list = MakeList(parent)
	lists[#lists + 1] = { list = list, parent = parent }
	return list
end

-- (the library's loot tables as they loaded: Instances.lua and Drops.lua read them, never change them)
-- (a global: the main chunk has as many locals as Lua 5.1 allows, 200)
LootTest = { lib = LibStub("LibForeverLoot-1.0") }
function LootTest.Of(instances)
	local out = {}
	for _, inst in ipairs(instances) do
		for _, boss in ipairs(inst.bosses) do
			out[boss] = table.concat(boss.loot, ",")
		end
	end
	return out
end
LootTest.before = { LootTest.Of(LootTest.lib.instances) }
LootTest.firstCopy, LootTest.firstInstance = LootTest.lib.instances, ns.Instances[1]
Check(#ns.Instances == #LootTest.lib.instances and #ns.Instances >= 38 and ns.LootVersion == LootTest.lib.version,
	"the dungeons: LibForeverLoot's " .. tostring(LootTest.lib.version) .. ", " .. #ns.Instances)

Mock.FireEvent("ADDON_LOADED", "dLootTable")
if Mock.skin then
	Mock.Call(Mock.skin.fn, Mock.skin.S)
end
-- another addon loaded after dLootTable, with a newer copy of LibForeverLoot (GearSetImprover, say): its
-- data wins, and at login Instances.lua makes the dungeons again from it
do
	local dir = "Libs/LibForeverLoot/"
	local xml = assert(io.open(dir .. "lib.xml", "rb"))
	for script in xml:read("*a"):gmatch('<Script file="([^"]+)"/>') do
		local file = assert(io.open(dir .. script:gsub("\\", "/"), "rb"))
		local text = file:read("*a"):gsub('("LibForeverLoot%-1%.0", )(%d+)', function(head, minor)
			return head .. (tonumber(minor) + 1)
		end, 1)
		file:close()
		Mock.Call(assert(loadstring(text, "@" .. dir .. script)), "GearSetImprover", {})
	end
	xml:close()
end
Check(LootTest.lib.instances ~= LootTest.firstCopy and ns.Instances[1] == LootTest.firstInstance,
	"a newer LibForeverLoot after dLootTable: no change before login")
LootTest.before[2] = LootTest.Of(LootTest.lib.instances)
LootTest.extras = ns.InstanceExtras
Mock.FireEvent("PLAYER_LOGIN")
Mock.RunTimers()
do
	local records, fromNewer = {}, true
	for _, inst in ipairs(LootTest.lib.instances) do
		for _, boss in ipairs(inst.bosses) do
			records[boss] = true
		end
	end
	for _, inst in ipairs(ns.Instances) do
		for _, boss in ipairs(inst.bosses) do
			fromNewer = fromNewer and (not boss.lib or records[boss.lib])
		end
	end
	Check(ns.Instances[1] ~= LootTest.firstInstance and #ns.Instances == #LootTest.lib.instances and fromNewer,
		"the dungeons made again at login from the newer copy")
	Check(LootTest.extras and ns.InstanceExtras == nil, "Data/Instances.lua's extras let go after login")
end

-- what Data/Instances.lua adds to the library's dungeons (Instances.lua): each instance's floors and
-- quests; the loot QuestieDB's traces add, the shared loot shown once, in the shared record, and none
-- of the library's items a record isn't to show
do
	local function Key(rec)
		if rec.encounter then
			return rec.encounter
		elseif rec.kind == "shared" or rec.kind == "trash" then
			return rec.kind
		end
		return rec.creatures and rec.creatures[1] and "n" .. rec.creatures[1]
			or rec.objects and rec.objects[1] and "o" .. rec.objects[1] or rec.name
	end
	local function Has(boss, item)
		for i = 1, #boss.loot, 2 do
			if boss.loot[i] == item then
				return true
			end
		end
	end
	local matched, fields, shared, added, dropped = 0, true, true, true, true
	for _, inst in ipairs(ns.Instances) do
		local x = LootTest.extras[inst.map .. ":" .. (inst.gfa[1] or 0)]
		if x then
			matched = matched + 1
			fields = fields and inst.floors == x.floors and (inst.quests == x.quests or not x.quests)
			local byKey = {}
			for _, boss in ipairs(inst.bosses) do
				byKey[boss.lib and Key(boss.lib) or "shared"] = boss
			end
			for i = 1, #(x.shared or {}), 2 do
				local item = x.shared[i]
				shared = shared and byKey.shared and Has(byKey.shared, item)
				for _, boss in ipairs(inst.bosses) do
					shared = shared and (boss.shared or not Has(boss, item))
				end
			end
			for key, list in pairs(x.loot or {}) do
				for i = 1, #list, 2 do
					added = added and (not byKey[key] or Has(byKey[key], list[i]))
				end
			end
			for key, list in pairs(x.drop or {}) do
				for _, item in ipairs(list) do
					dropped = dropped and not (byKey[key] and Has(byKey[key], item))
				end
			end
		end
	end
	Check(matched >= 30, "the extras found their instances: " .. matched)
	Check(fields, "the instances' floors and quests from the extras")
	Check(shared, "the extras' shared loot in each shared record, on none of the others")
	Check(added and dropped, "the extras' loot on its records, and what they drop not")
end
Check(ns.db and ns.db.dock == false and ns.db.inOpenMap == true and ns.db.settingsVersion == 3, "saved settings made")
Check(type(ns.db.minimap) == "table" and ns.db.minimap.hide == false, "the minimap button's settings")
Check(ns.db.gridLoot == nil, "the lists as a table by default")
-- (the grid look for the tests that lay out cells side by side; the settings' test switches it)
ns.db.gridLoot = true

-- the addon's text in every client language: each file the Russian one's keys, in its order, each
-- with the key's placeholders in theirs (Lua's format has no positions); the player's own in use
;(function()
	local function Pairs(path)
		local file = assert(io.open(path, "rb"))
		local text = file:read("*a")
		file:close()
		Check(not text:find("\r", 1, true) and text:sub(1, 3) ~= "\239\187\191", path .. ": LF, no BOM")
		local list = {}
		for line in text:gmatch("[^\n]+") do
			local key, value = line:match('^L%["(.-)"%] = "(.*)"$')
			if key then
				list[#list + 1] = { key, value }
			end
		end
		return list
	end
	local function Placeholders(text)
		local out = {}
		for spec in text:gmatch("%%[-0-9.]*[sdf%%]") do
			out[#out + 1] = spec
		end
		return table.concat(out, " ")
	end
	local russian = Pairs("Locales/ruRU.lua")
	Check(#russian > 250, "the Russian file: every string")
	for _, code in ipairs({ "deDE", "esES", "esMX", "frFR", "itIT", "koKR", "ptBR", "zhCN", "zhTW" }) do
		local list = Pairs("Locales/" .. code .. ".lua")
		Check(#list == #russian, code .. ": as many strings as the Russian file")
		for i, pair in ipairs(russian) do
			local mine = list[i]
			Check(mine and mine[1] == pair[1], code .. ": " .. pair[1])
			Check(mine and mine[2] ~= "" and Placeholders(mine[2]) == Placeholders(pair[1]), code .. ": the placeholders of " .. pair[1])
		end
	end
	if locale ~= "enUS" then
		Check(ns.L["Loot"] ~= "Loot" and ns.L["Grouping: by level"] ~= "Grouping: by level", locale .. ": the addon's text in it")
	end
end)()
if old then
	-- (1.0's window, 900 wide, made as wide as the loot grid's two columns need)
	Check(ns.db.window.w == 1000 and ns.db.window.h == 600, "the old window widened for the grid")
	-- (switched off once by the update, kept as the player sets it after that)
	ns.db.dock = true
	ns.db.window.w = 800
	Mock.FireEvent("ADDON_LOADED", "dLootTable")
	Check(ns.db.dock == true and ns.db.settingsVersion == 3 and ns.db.window.w == 800, "the update's changes made once")
end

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
		-- (the small icon at its right end: hovered, right-clicked; its left click opens another tab)
		local second = entry.second
		if second then
			Mock.Call(second.onEnter, entry, fakeRow)
			hovered = hovered + 1
			GameTooltip:Hide()
			if second.onClick then
				Mock.Call(second.onClick, entry, "RightButton", fakeRow)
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

local TABS = { "dungeons", "raids", "professions", "factions", "pvp", "sets", "events" }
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
				-- (each boss chosen in turn: its loot, a boss at a time)
				for _, boss in ipairs(inst and inst.bosses or {}) do
					frame.instance:FocusBoss(boss)
					Poke(frame.instance.list, { "LeftButton" })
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
-- names in the player's language: the items the game hasn't sent asked for once a search starts,
-- and the search again as they arrive (the quality filter off: the first such item is a plain one)
Mock.itemsLoaded = false
local minQuality = ns.db.minQuality
ns.db.minQuality = 0
local unloaded
for id in pairs(ns.Views.AllSources()) do
	if id % 3 == 0 and ns.ItemQuality[id] and (not unloaded or id < unloaded) then
		unloaded = id
	end
end
local probe = "item " .. unloaded
local function Found()
	for _, entry in ipairs(frame.page.list.entries) do
		if entry.item == unloaded then
			return true
		end
	end
	return false
end
Mock.itemRequests = {}
Browser:Search(probe)
Mock.RunTimers()
Check(not Found(), "an item the game hasn't sent: not found by its name in the game's language")
local firstAsked = false
for _, id in ipairs(Mock.itemRequests) do
	firstAsked = firstAsked or id == unloaded
end
Check(firstAsked, "the items' names asked for")
local namesFired = 0
ns.On("ItemNames", function()
	namesFired = namesFired + 1
end)
Mock.itemsLoaded = true
Mock.FireEvent("GET_ITEM_INFO_RECEIVED", unloaded, true)
Mock.RunTimers()
Check(namesFired == 1, "names arrived: told once")

Check(Found(), "found by its name once the game sent it")
for _ = 1, 150 do
	Mock.RunTimers()
end
local asked = {}
for _, id in ipairs(Mock.itemRequests) do
	asked[id] = (asked[id] or 0) + 1
end
local missing = 0
for id in pairs(ns.ItemQuality) do
	if id % 3 == 0 and asked[id] ~= 1 then
		missing = missing + 1
	end
end
Check(missing == 0, "every item the game hadn't sent asked for, once (" .. missing .. " not)")
Browser:ClearSearch()
Mock.itemsLoaded = false
ns.db.minQuality = minQuality
for _, text in ipairs({ "dead", "Thunderfury", "Мёртвые", "Onyxia", "zzzzzz", "a", "" }) do
	Browser:Search(text)
	Mock.RunTimers()
	for _, list in ipairs(VisibleLists()) do
		Poke(list, { "LeftButton" })
	end
end
Browser:ClearSearch()

-- the look: flat by default with or without EllesmereUI, switched both ways (/dlt flat), live; every
-- switch of the settings (the shared window's dLootTable page) clicked there and back
local Skin = ns.Skin
local UI = ns.DanpielUI
Check(Skin:Flat() == true, "flat by default with or without EllesmereUI")
Browser:ToggleSettings()
local settings = UI.frame and UI.frame.hosts.dLootTable and UI.frame.hosts.dLootTable.settings
Check(settings ~= nil and Browser:SettingsShown(), "the settings: the shared window at dLootTable's page")
for _, child in ipairs(settings.__children) do
	if child.__kind == "CheckButton" then
		Mock.Run(child, "OnShow")
		for _ = 1, 2 do
			child:SetChecked(not child:GetChecked())
			child:Click()
			Mock.RunTimers()
		end
	end
end
Check(Skin:Flat() == true and ns.db.openHere ~= false, "the settings' switches back as they were")
for _, flat in ipairs({ true, false, true }) do
	Skin:SetFlat(flat)
	Mock.RunTimers()
	Check(Skin:Flat() == flat, "the look switched to " .. tostring(flat))
	local r, g, b = Skin:Accent()
	Check(type(r) == "number" and type(g) == "number" and type(b) == "number", "an accent colour")
	-- the tabs: flat ones lower than the game's, all on their bottom edge above the lists
	for _, tabs in ipairs({ frame.tabs, frame.instance.tabs, ns.Dock.frame and ns.Dock.frame.view.tabs }) do
		for i, tab in ipairs(tabs) do
			Check(tab:GetHeight() == (flat and 22 or 37), "the tabs' height in this look")
			Check(tab:GetPoint(1) == (i == 1 and "BOTTOMLEFT" or "LEFT"), "the tabs stand on their bottom edge")
		end
	end
end
Mock.Call(SlashCmdList.DLOOTTABLE, "flat")
Mock.Call(SlashCmdList.DLOOTTABLE, "flat")
Check(Skin:Flat() == true, "/dlt flat twice: as it was")
Browser:ShowSettings(false)
Check(not Browser:SettingsShown(), "the settings put away")

;(function()
	-- the settings: a button by Favorites, no tab of their own; the shared window at dLootTable's
	-- page beside the lists, every setting; OpenMap's only with OpenMap
	for _, t in ipairs(frame.tabs) do
		Check(t.key ~= "settings", "no Settings tab")
	end
	Check(frame.settingsButton ~= nil and frame.layout == nil, "a Settings button, no Table/Grid button")
	frame.settingsButton:Click()
	Check(Browser:SettingsShown() and frame.nav:IsShown() and frame.content:IsShown(), "the settings in their own window, the lists where they were")
	local parts = settings.parts
	Check(#parts == 4 and parts[1].checks[4]:IsShown() and parts[2].checks[1]:IsShown() and parts[3].checks[2]:IsShown(), "the general, list and quest settings always")
	Check(parts[4].title:IsShown() and parts[4].checks[1]:IsShown() and parts[4].checks[2]:IsShown(), "OpenMap's settings with OpenMap")
	local api = OpenMapAPI
	OpenMapAPI = nil
	settings.Layout()
	Check(not parts[4].title:IsShown() and not parts[4].checks[1]:IsShown() and not parts[4].checks[2]:IsShown(), "and not without it")
	OpenMapAPI = api
	settings.Layout()

	-- the lists' look from the settings' two cards (each with a preview): every list follows at once,
	-- the loot, a profession's recipes, the favorites
	local quality = ns.db.minQuality
	ns.db.minQuality = 0
	local choice = parts[2].checks[1]
	Check(choice.cards and #choice.cards == 2 and choice.cards[1].canvas and choice.cards[2].canvas, "a card for each look, with its preview")
	local function MostInALine(list)
		local most, lines = 0, {}
		for _, e in ipairs(list.entries) do
			if e.cell and e._y then
				lines[e._y] = (lines[e._y] or 0) + 1
				most = math.max(most, lines[e._y])
			end
		end
		return most
	end
	local lw
	for _, prof in ipairs(ns.Professions) do
		if prof.id == 165 then
			lw = prof
		end
	end
	local pages = {
		function()
			Browser:Open("dungeons", ns.InstanceKey(ns.Instances[1]))
			frame.instance:SetTab("loot")
			-- (the boss with the most loot: groups of more than one)
			local most
			for _, boss in ipairs(frame.instance.inst.bosses) do
				if not most or #(boss.loot or {}) > #(most.loot or {}) then
					most = boss
				end
			end
			frame.instance:Choose(most)
			return frame.instance.list
		end,
		function()
			for _, section in ipairs(ns.Views.ProfessionSections(lw).list) do
				if #section.things >= 6 then
					Browser:Open("professions", lw.id .. ":" .. section.key)
					break
				end
			end
			return frame.page.list
		end,
	}
	local function page(tab, key)
		pages[#pages + 1] = function()
			Browser:Open(tab, key)
			return frame.page.list
		end
	end
	page("sets", "class:1")
	page("pvp", "honor")
	for _, faction in ipairs(ns.Factions) do
		local found
		for _, section in ipairs(ns.Views.FactionSections(faction).list) do
			-- A new standing starts a new row. Pick two items under one heading.
			local pair = false
			for i = 3, #section.things, 2 do
				if section.things[i] == section.things[i - 2] then pair = true end
			end
			if pair then
				page("factions", faction.id .. ":" .. section.key)
				found = true
				break
			end
		end
		if found then break end
	end
	for _, event in ipairs(ns.Events) do
		if #event.items >= 6 then
			pages[#pages + 1] = function()
				Browser:Open("events", event.id)
				Browser:SetPageTab("items")
				return frame.page.list
			end
			break
		end
	end
	pages[#pages + 1] = function()
		Browser:Open("raids", ns.Providers.raids.Nav("")[1].key)
		frame.instance:SetTab("loot")
		return frame.instance.list
	end
	Check(#pages == 7, "layout tested on all seven tabs")
	local favorites = ns.db.favorites
	pages[#pages + 1] = function()
		ns.db.favorites = { [18801] = true, [18802] = true, [18803] = true }
		Browser:Overlay("saved")
		return frame.page.list
	end
	for index, open in ipairs(pages) do
		local list = open()
		list.scroll:SetWidth(800)
		choice.cards[1]:Click()
		Check(ns.db.gridLoot == nil and MostInALine(list) == 1, "the table: one to a line")
		choice.cards[2]:Click()
		Check(ns.db.gridLoot == true and MostInALine(list) > 1, "the grid: side by side on page " .. index .. " " .. tostring(Browser.key) .. " rows " .. #list.entries)
	end
	ns.db.minQuality = quality
	ns.db.favorites = favorites
	Browser:Open("events")
	Browser:SetPageTab("quests")
	frame.settingsButton:Click()
	Check(not Browser:SettingsShown(), "the button again: the settings put away")
end)()

;(function()
	-- Scarlet Monastery: every boss on its wing's floor (where players fought it: EG Link), with its
	-- portrait; the bosses' portraits in the lists and on the map, with their names
	local wings = 0
	for _, inst in ipairs(ns.Instances) do
		if inst.map == 189 then
			wings = wings + 1
			for _, boss in ipairs(inst.bosses) do
				-- (but a rare no one has seen fought there yet: AtlasLoot's Fallen Champion)
				if not boss.trash and not boss.shared and boss.name ~= "Fallen Champion" then
					local place = ns.BossPlaces[189][boss.name]
					Check(place and place[1] == inst.floors[1] and place[2] > 0 and place[2] < 1 and place[3] > 0 and place[3] < 1,
						boss.name .. ": on its wing's floor")
					Check(type(boss.look) == "number" and boss.look > 0, boss.name .. ": its portrait")
				end
			end
			Browser:Open("dungeons", ns.InstanceKey(inst))
			local view = frame.instance
			view:SetTab("loot")
			for _, entry in ipairs(view.bosses.entries) do
				local boss = entry.boss
				if boss then
					local own = entry.icon and entry.icon ~= ns.Widgets.SKULL and not entry.portrait
					if boss.trash or boss.shared then
						Check(own, "the boss column: " .. boss.name .. ", an icon of its own")
					else
						Check(entry.portrait == boss.look and entry.icon == ns.Widgets.SKULL, "the boss column: " .. boss.name .. "'s portrait")
					end
				else
					Check(entry.icon ~= nil, "All loot: an icon")
				end
			end
			Check(view.list.entries[1].portrait == view:Chosen().look, "the chosen boss's portrait over its loot")
			local drawn = 0
			for _, row in ipairs(view.bosses.rows or {}) do
				if row:IsShown() and row.entry and row.entry.portrait then
					drawn = drawn + 1
					Check(row.icon:GetTexture() == "portrait:" .. row.entry.portrait, "a row: the portrait in the icon's place")
				elseif row:IsShown() and row.entry and row.entry.icon then
					Check(row.icon:GetTexture() == row.entry.icon, "a row: its icon")
				end
			end
			Check(drawn >= 1, "the boss column drawn with portraits")
			-- another boss chosen: its row lit, with its entrance (the light sweeping it); the others not
			local other
			for _, boss in ipairs(inst.bosses) do
				if boss ~= view:Chosen() and not boss.trash and not boss.shared then
					other = other or boss
				end
			end
			if other then
				view:Choose(other)
				local lit, dark = 0, 0
				for _, row in ipairs(view.bosses.rows or {}) do
					if row:IsShown() and row.entry then
						if row.entry.boss == other then
							lit = lit + 1
							Check(row.sel.fill:IsShown() and row.sel.bar:IsShown() and row.sel.shineL:IsShown(),
								"the chosen boss's row: lit, the light sweeping it")
						elseif row.sel.fill:IsShown() or row.sel.shineL:IsShown() then
							dark = dark + 1
						end
					end
				end
				Check(lit == 1 and dark == 0, "one row lit in the boss column: " .. lit .. ", " .. dark)
				view:Refresh(true)
				for _, row in ipairs(view.bosses.rows or {}) do
					if row:IsShown() and row.entry and row.entry.boss == other then
						Check(row.sel.fill:IsShown() and not row.sel.shineL:IsShown(), "the same boss again: lit, no second entrance")
					end
				end
			end
			view:SetTab("map")
			local shown = 0
			for _, pin in ipairs(view.map.pins) do
				if pin:IsShown() then
					shown = shown + 1
					Check(pin.label:GetText() == ns.BossName(pin.boss), "a pin: the boss's name under it")
					Check(pin.portrait:GetTexture() == "portrait:" .. pin.boss.look, "a pin: its portrait")
				end
			end
			Check(shown >= 1, inst.name .. ": its bosses on the map")
			view:SetTab("loot")
		end
	end
	Check(wings == 4, "Scarlet Monastery's four wings")
	-- a row: the portrait drawn in the icon's place; where the game draws none, the stand-in
	local Portrait = ns.Widgets.Portrait
	local texture = frame:CreateTexture()
	Check(Portrait(texture, 2044) and texture:GetTexture() == "portrait:2044", "a portrait drawn")
	texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	Check(Portrait(texture, 2044) and texture.__texCoord[1] == 0 and texture.__texCoord[2] == 1,
		"an item icon's crop undone for the portrait")
	-- (a pin's round texture: the game refuses its tex coords, the portrait is drawn all the same)
	local round = frame:CreateTexture()
	round:SetMask("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	Check(Portrait(round, 2044) and round:GetTexture() == "portrait:2044", "a round texture: its portrait")
	Check(not Portrait(texture, nil), "no look: none")
	local draw = SetPortraitTextureFromCreatureDisplayID
	SetPortraitTextureFromCreatureDisplayID = function() end
	Check(not Portrait(texture, 2044), "the game drew nothing: none")
	SetPortraitTextureFromCreatureDisplayID = nil
	Check(not Portrait(texture, 2044), "a client without the call: none")
	SetPortraitTextureFromCreatureDisplayID = draw
	-- (a model the client has yet to fetch: nothing at first, the portrait when it's asked for again)
	Mock.RunTimers()
	local ready = false
	SetPortraitTextureFromCreatureDisplayID = function(t, look)
		if ready then
			draw(t, look)
		end
	end
	local late, other = frame:CreateTexture(), frame:CreateTexture()
	local pin = CreateFrame("Button", nil, frame)
	ns.Widgets.PinPortrait(pin, 2044)
	Check(not Portrait(late, 2044) and not Portrait(other, 2041), "a model not there yet: no portrait")
	late:SetTexture("icon")
	other:SetTexture("icon")
	Check(pin.skull:GetTexture() == ns.Widgets.SKULL and pin.portrait:GetTexture() == nil, "a pin meanwhile: the skull under it")
	Portrait(other, nil)
	ready = true
	Mock.RunTimers()
	Check(late:GetTexture() == "portrait:2044" and pin.portrait:GetTexture() == "portrait:2044",
		"the model there: the portrait in the stand-in's place")
	Check(other:GetTexture() == "icon", "a texture that's something else by then: left alone")
	SetPortraitTextureFromCreatureDisplayID = draw
	-- the folded lists beside OpenMap's map: each boss's header with its portrait
	local compact = ns.InstanceView:Create(frame, true)
	for _, inst in ipairs(ns.Instances) do
		if inst.name == "Scarlet Monastery - Cathedral" then
			compact:SetInstance(inst)
		end
	end
	local headers = 0
	for _, entry in ipairs(compact.list.entries) do
		if entry.kind == "header" and entry.boss and not entry.boss.trash and not entry.boss.shared then
			headers = headers + 1
			Check(entry.portrait == entry.boss.look, "a boss's header: its portrait")
		end
	end
	Check(headers == 2, "the Cathedral's two bosses")
	compact:Hide()
end)()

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
	local oldCtrl, oldShift = IsControlKeyDown, IsShiftKeyDown
	IsControlKeyDown = function() return true end
	Mock.Run(long.scroll, "OnMouseWheel", 1)
	Check(long.scroll:GetVerticalScroll() == 0, "ctrl-wheel to start")
	IsControlKeyDown = function() return false end
	IsShiftKeyDown = function() return true end
	Mock.Run(long.scroll, "OnMouseWheel", -1)
	Check(long.scroll:GetVerticalScroll() > 0, "shift-wheel pages")
	IsControlKeyDown = function() return true end
	Mock.Run(long.scroll, "OnMouseWheel", -1)
	Check(long.scroll:GetVerticalScroll() == long:Range(), "ctrl-wheel to end")
	IsControlKeyDown, IsShiftKeyDown = oldCtrl, oldShift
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

-- the dungeons for the player's level in sight without scrolling, coloured by how they sit with it
do
	local nav = frame.navList
	local FIT = ns.Views.FIT_COLORS
	-- (each fitting entry in sight: from the list's scroll to its height below)
	local function InSight(entry)
		local top = nav.scroll:GetVerticalScroll()
		return entry._y >= top - 0.5 and entry._y + entry._h <= top + nav.scroll:GetHeight() + 0.5
	end
	local function Fitting()
		local fit = {}
		for _, entry in ipairs(nav.entries) do
			if entry.fit then
				fit[#fit + 1] = entry
			end
		end
		return fit
	end
	local function Entry(map)
		for _, entry in ipairs(nav.entries) do
			if entry.inst and entry.inst.map == map then
				return entry
			end
		end
	end
	-- (a short window: the list scrolls)
	nav.scroll:SetHeight(200)
	Mock.level = 40
	Browser:SelectTab("raids")
	Browser:SelectTab("dungeons")
	Mock.RunTimers()
	local fit = Fitting()
	Check(#fit >= 4, "dungeons for level 40: " .. #fit)
	for _, entry in ipairs(fit) do
		Check(entry.inst.min <= 40 and entry.inst.max >= 40 and entry.rightColor == FIT.fit, "for level 40: " .. entry.inst.name)
		Check(InSight(entry), "in sight without scrolling: " .. entry.inst.name)
	end
	Check(nav.scroll:GetVerticalScroll() > 0 and nav.scroll:GetVerticalScroll() == fit[1]._y, "the list scrolled to the first of them")
	local rfc = Entry(389)
	Check(rfc and rfc.level == "low" and rfc.rightColor == FIT.low and not rfc.fit, "Ragefire Chasm: past it, grey")
	-- (none but those: any other's levels miss 40)
	for _, entry in ipairs(nav.entries) do
		if entry.inst and not entry.fit then
			Check(entry.inst.world or entry.inst.min > 40 or entry.inst.max < 40, "not for level 40: " .. entry.inst.name)
		end
	end
	-- the list scrolled away; the window opened again: back at them
	nav.scroll:SetVerticalScroll(0)
	frame:Hide()
	frame:Show()
	Mock.RunTimers()
	Check(nav.scroll:GetVerticalScroll() == fit[1]._y, "the window opened again: back at them")
	-- no dungeon chosen yet: the first for the player's level
	ns.db.selected.dungeons = nil
	Browser:SelectTab("dungeons")
	Mock.RunTimers()
	Check(Browser.key == fit[1].key and frame.instance.inst == fit[1].inst, "none chosen yet: the first for the level opens")
	-- one opened from elsewhere: in sight, whatever its level
	Browser:Open("dungeons", rfc.key)
	Mock.RunTimers()
	Check(frame.instance.inst.map == 389 and InSight(Entry(389)), "Ragefire Chasm opened from elsewhere: in sight")
	-- level 10: none fit, the list at the first still ahead (Ragefire Chasm, 13: orange)
	Mock.level = 10
	nav.scroll:SetVerticalScroll(100)
	Browser:SelectTab("dungeons")
	Mock.RunTimers()
	Check(#Fitting() == 0 and Entry(389).level == "soon" and Entry(389).rightColor == FIT.soon, "level 10: Ragefire Chasm soon, orange")
	Check(nav.scroll:GetVerticalScroll() == 0, "and the list at its top")
	Check(Entry(1583) == nil or Entry(1583).level == "high", "the rest far ahead")
	-- level 60: the last ones, the list as far down as it goes
	Mock.level = 60
	Browser:SelectTab("dungeons")
	Mock.RunTimers()
	fit = Fitting()
	Check(#fit >= 8 and InSight(fit[1]), "level 60: the first of the last ones in sight")
	Check(nav.scroll:GetVerticalScroll() == math.min(fit[1]._y, nav.scroll:GetVerticalScrollRange()), "scrolled as far as it goes")
	-- raids: red below 60, green at it; the world's bosses uncoloured
	Browser:SelectTab("raids")
	Mock.RunTimers()
	for _, entry in ipairs(nav.entries) do
		if entry.inst and not entry.inst.world then
			Check(entry.fit and entry.rightColor == FIT.fit, "a raid for level 60: " .. entry.inst.name)
		elseif entry.inst then
			Check(entry.level == nil and entry.rightColor == nil, "the world's bosses: no level to fit")
		end
	end
	Mock.level = 50
	Browser:SelectTab("raids")
	Mock.RunTimers()
	for _, entry in ipairs(nav.entries) do
		if entry.inst and not entry.inst.world then
			Check(entry.level == "high" and entry.rightColor == FIT.high, "a raid at level 50: far ahead, red")
		end
	end
	Mock.level = nil
	nav.scroll:SetHeight(0)
	Browser:Open("dungeons", ns.InstanceKey(deadmines), deadmines.bosses[#deadmines.bosses])
	Mock.RunTimers()
end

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

-- the minimap button: its own, or LibDBIcon's when another addon brought it
local function MinimapShown()
	if Mock.dbicon then
		return Mock.dbicon.buttons.dLootTable.shown
	end
	return dLootTableMinimapButton:IsShown()
end
local launcher
if Mock.dbicon then
	Check(Mock.dbicon.buttons.dLootTable ~= nil and _G.dLootTableMinimapButton == nil, "the minimap button through LibDBIcon")
	launcher = Mock.dbicon.object
	Check(launcher.type == "launcher" and launcher.icon == ns.ICON, "LibDataBroker's launcher")
	GameTooltip:ClearLines()
	Mock.Call(launcher.OnTooltipShow, GameTooltip)
	Check(GameTooltip:NumLines() >= 3, "the minimap button's tooltip")
else
	local button = _G.dLootTableMinimapButton
	Check(button and button:IsShown() and button:GetPoint(1) == "CENTER", "the minimap button of its own")
	Mock.Run(button, "OnEnter")
	Check(GameTooltip:NumLines() >= 3, "the minimap button's tooltip")
	Mock.Run(button, "OnLeave")
	-- dragged round the edge: the cursor (500, 400) from the minimap's middle (170, 170)
	for _, shape in ipairs({ "ROUND", "SQUARE" }) do
		Mock.minimapShape = shape
		Mock.Run(button, "OnDragStart")
		Mock.Run(button, "OnUpdate", 0.1)
		Mock.Run(button, "OnDragStop")
		local _, _, _, x, y = button:GetPoint(1)
		local angle = math.deg(math.atan2(400 - 170, 500 - 170))
		Check(math.abs(ns.db.minimap.minimapPos - angle) < 0.01, "dragged to the cursor's angle")
		Check(x > 0 and y > 0 and (shape == "SQUARE" and math.abs(x - 75) < 0.01 or shape == "ROUND" and math.abs(x * x + y * y - 75 * 75) < 0.01), "on the " .. shape:lower() .. " minimap's edge")
		Check(button:GetScript("OnUpdate") == nil, "the drag ends")
	end
	Mock.minimapShape = nil
	launcher = { OnClick = button:GetScript("OnClick") }
end
Browser.frame:Hide()
Mock.Call(launcher.OnClick, nil, "LeftButton")
Check(Browser:IsShown(), "the minimap button opens the window")
Mock.Call(launcher.OnClick, nil, "LeftButton")
Check(not Browser:IsShown(), "and closes it")
Mock.Call(launcher.OnClick, nil, "RightButton")
Check(Browser:SettingsShown(), "a right-click: the settings (the shared window, at dLootTable's page)")
Mock.Call(launcher.OnClick, nil, "RightButton")
Check(not Browser:SettingsShown(), "a right-click again: the settings put away")
Browser.frame:Hide()
Mock.Call(SlashCmdList.DLOOTTABLE, "minimap")
Check(ns.db.minimap.hide == true and not MinimapShown(), "/dlt minimap hides it")
Mock.Call(SlashCmdList.DLOOTTABLE, "minimap")
Check(ns.db.minimap.hide == false and MinimapShown(), "and shows it again")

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
-- the game's own sell price line: there by default, gone with /dlt sellprice, back with it again
local SELL_PRICE = Enum.TooltipDataLineType.SellPrice
Check(ns.db.sellPrice == true and not Mock.LineTaken(GameTooltip, SELL_PRICE), "the game's sell price line by default")
Mock.Call(SlashCmdList.DLOOTTABLE, "sellprice")
Check(ns.db.sellPrice == false and Mock.LineTaken(GameTooltip, SELL_PRICE), "/dlt sellprice hides it")
Check(Mock.LineTaken(ItemRefTooltip, SELL_PRICE), "in every tooltip")
Mock.Call(SlashCmdList.DLOOTTABLE, "sellprice")
Check(ns.db.sellPrice == true and not Mock.LineTaken(GameTooltip, SELL_PRICE), "and shows it again")

------------------------------------------------------------------------
-- Where else items drop: LibForeverLoot's creatures and chests, after the other sources
------------------------------------------------------------------------

do
	local Views, L = ns.Views, ns.L
	local LFL = ns.LootLibrary()
	Check(LFL and LFL.GetItemDrops and LFL.IterateDropItems, "the library has the drops")
	-- an item only creatures out in the open world drop, hundreds of them (a world drop such as cloth), and
	-- one fought inside a dungeon drops
	local world, inside, recipe
	for id in LFL:IterateDropItems() do
		local list = Views.Sources(id)
		local first = list and list[1]
		if not world and Views.OnlyDrops(list) and first.kind == "drop" and first.npc and not first.inst
				and first.chance and list[#list].kind == "drops" and select(2, ns.Place("n" .. first.npc)) then
			world = id
		end
		for _, s in ipairs(list or {}) do
			if not inside and s.kind == "drop" and s.inst then
				inside = { id, s }
			end
		end
		if not recipe and list and Views.Teaches(id) and LFL:GetItemDrops(id)[1] then
			recipe = id
		end
	end
	Check(world and inside and recipe, "items only creatures drop, one a creature inside drops, a recipe that drops")
	local list = Views.Sources(world)
	local first, count = list[1], list[#list]
	local drops, total = LFL:GetItemDrops(world)
	Check(count.count == total and total > #drops, "a world drop: how many drop it in all, last")
	Check(Views.SourceText(first) == L["Dropped by %s"]:format(ns.PlaceText("n" .. first.npc)) .. " ("
		.. ns.ChanceText(first.chance) .. ")", "a creature out in the open world: its name, zone, place and chance: "
		.. Views.SourceText(first))
	Check(Views.SourceText(count) == L["Dropped by %d creatures in all"]:format(total), "and how many drop it in all")
	Check(ns.NPCs[first.npc] and ns.NPCs[first.npc][1] == drops[1].name, "the creature's name and place from the library")
	Check(Views.AllSources()[world] == true, "the search looks through the items only creatures drop too")
	-- in the item's tooltip: three lines and "+N more", all with Shift
	GameTooltip:SetOwner(UIParent)
	GameTooltip:SetItemByID(world)
	local short = GameTooltip:NumLines()
	Mock.shift = true
	GameTooltip:SetItemByID(world)
	Mock.shift = false
	Check(short == 1 + 3 + 1 and GameTooltip:NumLines() == 1 + #list, "a world drop's tooltip: three, then all with Shift")
	GameTooltip:Hide()
	-- clicked: a waypoint at the creature out in the open world; the dungeon of one fought inside
	local waypoints = {}
	TomTom = { AddWaypoint = function(_, uiMap, x, y, options)
		waypoints[#waypoints + 1] = { uiMap, x, y, options.title }
	end }
	local opened
	ns.GoToSource(first, function(...)
		opened = { ... }
	end)
	local name, uiMap, x, y = ns.Place("n" .. first.npc)
	local w = waypoints[1]
	Check(not opened and w and w[1] == uiMap and w[2] == x and w[3] == y and w[4] == name, "a creature out in the open world: a waypoint")
	ns.GoToSource(count, function(...)
		opened = { ... }
	end)
	Check(not opened and #waypoints == 1, "a count of them: nowhere to go")
	TomTom = nil
	local id, s = inside[1], inside[2]
	ns.GoToSource(s, function(...)
		opened = { ... }
	end)
	Check(opened and opened[1] == (s.inst.raid and "raids" or "dungeons") and opened[2] == ns.InstanceKey(s.inst),
		"a creature inside: its dungeon's tab")
	Check(Views.SourceText(s):find(ns.InstanceName(s.inst), 1, true), "and the dungeon in its line: " .. Views.SourceText(s))
	-- a creature inside a dungeon whose trash or shared loot has the item already says no more
	for _, inst in ipairs(ns.Instances) do
		for _, boss in ipairs(inst.bosses) do
			if boss.trash or boss.shared then
				for i = 1, #boss.loot, 2 do
					for _, source in ipairs(Views.Sources(boss.loot[i]) or {}) do
						Check(not (source.kind == "drop" and source.inst == inst),
							"no creature of a dungeon whose trash or shared loot has the item: " .. boss.loot[i])
					end
				end
			end
		end
	end
	-- nothing twice in where an item comes from: no two lines alike; "Teaches Engineering (300)" (what the
	-- line under a recipe's name says) only where nothing else is known; a recipe's vendors, quests,
	-- creatures and chests among the rest, but not the faction's vendor under its faction, nor a creature
	-- of a boss or a dungeon's trash listed already
	for _, s in ipairs(Views.Sources(recipe)) do
		Check(s.kind ~= "recipe", "a recipe that drops: no \"Teaches\" line: " .. Views.SourceText(s))
	end
	local vendor, quests, factionVendor, named, merged
	for id in pairs(Views.AllSources()) do
		local list = Views.Sources(id)
		local seen = {}
		for _, s in ipairs(list) do
			local text = Views.SourceText(s)
			Check(not seen[text], "no line twice: " .. id .. " " .. text)
			seen[text] = true
			Check(s.kind ~= "recipe" or #list == 1, "\"Teaches\" only alone: " .. id)
			if s.kind == "vendor" and not vendor and select(2, ns.Place("n" .. s.npc)) then
				vendor = { id, s }
			elseif s.kind == "quest" and #s.quests > 1 then
				quests = quests or { id, s }
			elseif s.kind == "craft" and s.named then
				named = named or s
			elseif s.kind == "faction" and #s.faction.vendors > 0 then
				for _, origin in ipairs(ns.RecipeSources[id] or {}) do
					if origin[1] == "v" then
						factionVendor = factionVendor or { id, s.faction, origin[2] }
					end
				end
			end
		end
		-- (the creatures both the library and the recipes' data name: one line each)
		if not merged and ns.RecipeSources[id] then
			local libDrops = {}
			for _, drop in ipairs(LFL:GetItemDrops(id)) do
				libDrops[drop.creature or -1] = true
			end
			for _, origin in ipairs(ns.RecipeSources[id]) do
				if origin[1] == "d" and libDrops[origin[2]] then
					merged = { id, origin[2] }
				end
			end
		end
	end
	Check(vendor and quests and named and factionVendor and merged,
		"recipes sold, given by each side's quest, two recipes at one skill, a faction's recipe, a creature in both")
	Check(Views.SourceText(vendor[2]) == L["Sold by %s"]:format(ns.PlaceText("n" .. vendor[2].npc)), "a vendor's line")
	local waypoints = {}
	TomTom = { AddWaypoint = function(_, uiMap, x, y, options)
		waypoints[#waypoints + 1] = { uiMap, x, y, options.title }
	end }
	local name, uiMap, x, y = ns.Place("n" .. vendor[2].npc)
	Check(ns.SourceWaypoint(vendor[2]) and waypoints[1] and waypoints[1][1] == uiMap and waypoints[1][2] == x
		and waypoints[1][4] == name, "a vendor clicked: a waypoint")
	local q = quests[2]
	Check(Views.SourceText(q) == L["Quest: %s"]:format(ns.QuestTitle(q.quest)), "a quest's line, once for both sides")
	for _, other in ipairs(q.quests) do
		Check(ns.QuestTitle(other) == ns.QuestTitle(q.quest), "the quests of one line have one title")
	end
	Check(Views.SourceText(named):find(Views.SpellName(named.recipe.s), 1, true), "two recipes at one skill: their names")
	for _, s in ipairs(Views.Sources(factionVendor[1])) do
		Check(not (s.kind == "vendor" and s.npc == factionVendor[3]), "a faction's vendor: under its faction only")
	end
	local lines = 0
	for _, s in ipairs(Views.Sources(merged[1])) do
		if s.kind == "drop" and s.npc == merged[2] then
			lines = lines + 1
		end
	end
	Check(lines <= 1, "a creature both datasets name: one line at most")
	TomTom = nil
	-- a copy of the library without the drops (an older one another addon brought): the rest as before
	local GetItemDrops, IterateDropItems = LFL.GetItemDrops, LFL.IterateDropItems
	LFL.GetItemDrops, LFL.IterateDropItems = nil, nil
	ns.Fire("Drops")
	Check(Views.Sources(world) == nil and not Views.AllSources()[world] and Views.Sources(item),
		"an older library: no drops, the other sources as before")
	LFL.GetItemDrops, LFL.IterateDropItems = GetItemDrops, IterateDropItems
	ns.Fire("Drops")
	Check(Views.Sources(world) ~= nil, "the drops again with the newer library")
end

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
Check(lines[#lines]:find(ns.L["The whole table: the Loot tab"], 1, true), "the section points to the Loot tab")

-- in OpenMap's own panel: its Loot tab's list is ours (its tab chosen from its settings, as it does)
local Embed = ns.Embed
Check(not (Embed.frame and Embed.frame:IsShown()), "nothing in OpenMap's panel before it has one")
local side = Mock.Widget("Frame", nil, OpenMapDungeonView)
OpenMapDungeonView.side = side
local box = Mock.Widget("Frame", nil, side)
side.scroll = Mock.Widget("ScrollFrame", nil, box)
side.tabs = {}
OpenMapDB = { worldmap = { dungeonTab = "loot", dungeonBosses = true, dungeonQuests = true } }
for i, key in ipairs({ "bosses", "quests", "loot" }) do
	local tab = Mock.Widget("Button", nil, side)
	tab.key = key
	tab:SetScript("OnClick", function()
		OpenMapDB.worldmap.dungeonTab = key
	end)
	side.tabs[i] = tab
end
ns.Dock.hooked = nil
Mock.RunTimers()
local function Embedded(want, message)
	local shown = Embed.frame and Embed.frame:IsShown() or false
	Check(shown == want and side.scroll:IsShown() == not want, message)
end
Embedded(true, "the loot table in OpenMap's Loot tab, its own list hidden")
Check(Embed.frame.view.inst == deadmines and Embed.frame.view.bare, "the Deadmines' loot in it")
Check(Embed.frame:GetParent() == box and Embed.frame:GetFrameLevel() == box:GetFrameLevel() + 20, "over the panel's list, under its rim")
for _, list in ipairs(VisibleLists()) do
	Poke(list, { "LeftButton" })
end
side.tabs[1]:Click()
Embedded(false, "another tab: OpenMap's own list back at once")
side.tabs[3]:Click()
Embedded(true, "the Loot tab again")
OpenMapDB.worldmap.dungeonTab = "floors"
Mock.RunTimers()
Embedded(false, "a tab this dungeon hasn't (one floor): OpenMap shows its first, not Loot")
OpenMapDB.worldmap.dungeonTab = "loot"
Mock.RunTimers()
Mock.Call(SlashCmdList.DLOOTTABLE, "openmap")
Embedded(false, "/dlt openmap: switched off")
Mock.Call(SlashCmdList.DLOOTTABLE, "openmap")
Embedded(true, "and on again")
side:Hide()
Mock.RunTimers()
Embedded(false, "the panel put away")
side:Show()
Mock.RunTimers()
Embedded(true, "and shown again")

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

;(function()
	-- OpenMap's boss pins: its tooltip in the player's language, a click opens that boss's loot in our
	-- list, a skull becomes the boss's portrait; a boss it pins nowhere (Scarlet Monastery's) a pin of ours
	local graveyard
	for _, inst in ipairs(ns.Instances) do
		if inst.name == "Scarlet Monastery - Graveyard" then
			graveyard = inst
		end
	end
	local vishas, thalnos = graveyard.bosses[1], graveyard.bosses[2]
	view.page = Mock.Widget("Frame", nil, view)
	view.page:SetSize(1002, 668)
	local theirs = Mock.Widget("Button", nil, view.page)
	theirs.name, theirs.index, theirs.displayID = "Interrogator Vishas", 1, false
	theirs.icon = theirs:CreateTexture()
	theirs.icon:SetTexture("skull")
	local before = 0
	theirs:SetScript("OnClick", function()
		before = before + 1
	end)
	view.bossPins = { theirs }
	Wing(sm, smFloors, "blizzard", 1, "Scarlet Monastery - Graveyard")
	Check(theirs.icon:GetTexture() == "portrait:" .. vishas.look, "OpenMap's skull: the boss's portrait")
	theirs.icon:SetTexture("skull")
	Mock.RunTimers()
	Check(theirs.icon:GetTexture() == "portrait:" .. vishas.look, "and again when OpenMap draws its skull again")
	local ours = {}
	for _, pin in ipairs(ns.Pins.ours) do
		if pin:IsShown() then
			ours[pin.boss] = pin
		end
	end
	Check(ours[thalnos] and not ours[vishas], "a pin of ours for each boss OpenMap pins none of")
	local place = ns.BossPlaces[189]["Bloodmage Thalnos"]
	local point, relative, relPoint, x, y = ours[thalnos]:GetPoint(1)
	Check(point == "CENTER" and relative == view.page and relPoint == "TOPLEFT"
		and math.abs(x - place[2] * 1002) < 0.01 and math.abs(y + place[3] * 668) < 0.01, "where Data/Maps.lua has it on the picture")
	Check(ours[thalnos].portrait:GetTexture() == "portrait:" .. thalnos.look, "with its portrait")
	view.page:SetSize(501, 334)
	Mock.Run(view.page, "OnSizeChanged")
	point, relative, relPoint, x = ours[thalnos]:GetPoint(1)
	Check(math.abs(x - place[2] * 501) < 0.01, "and there again at another zoom")
	Mock.Run(theirs, "OnEnter")
	Check(GameTooltip.__lines[1] == "1. " .. ns.BossName(vishas), "OpenMap's pin: the boss in the player's language")
	Mock.Run(ours[thalnos], "OnEnter")
	Check(GameTooltip.__lines[1]:find(ns.BossName(thalnos), 1, true), "ours too")
	GameTooltip:Hide()
	-- the clicks: that boss's loot in the panel beside the map
	local dock = ns.Dock.frame.view
	local focus, focused = dock.FocusBoss, nil
	dock.FocusBoss = function(v, boss)
		focused = boss
		return focus(v, boss)
	end
	theirs:Click()
	Check(focused == vishas and before == 1, "a click on OpenMap's pin: its loot in our panel, OpenMap's own click as well")
	ours[thalnos]:Click()
	Check(focused == thalnos and ns.db.collapsed["189:Bloodmage Thalnos"] == false, "a click on ours: its loot, unfolded")
	-- its name lit, and once the list is there a light over it and its loot
	Mock.RunTimers()
	local header, lit
	for _, entry in ipairs(dock.list.entries) do
		if entry.kind == "header" and entry.selected then
			lit = (lit or 0) + 1
			header = entry
		end
	end
	Check(lit == 1 and header.boss == thalnos, "the boss picked on the map: its name lit")
	local spot = dock.list.spot
	Check(spot and spot:IsShown() and select(5, spot:GetPoint(1)) == -header._y and spot:GetHeight() > header._h,
		"a light over the boss picked on the map and its loot")
	dock.FocusBoss = focus
	-- no panel beside the map: OpenMap's Loot tab brought up, our list in it at the boss
	ns.db.dock = false
	OpenMapDB.worldmap.dungeonTab = "bosses"
	Mock.RunTimers()
	Embedded(false, "OpenMap's Bosses tab")
	ours[thalnos]:Click()
	Embedded(true, "a pin's click: its Loot tab, our list in it")
	ns.db.dock = true
	-- OpenMap's bosses switched off, or a map not the game's: no pins of ours
	OpenMapDB.worldmap.dungeonBosses = false
	Mock.RunTimers()
	Check(not ours[thalnos]:IsShown(), "OpenMap's bosses off: none of ours either")
	OpenMapDB.worldmap.dungeonBosses = true
	Wing(sm, smFloors, "minimap", 1, "Scarlet Monastery - Graveyard")
	Check(not ours[thalnos]:IsShown(), "on a map of OpenMap's own floors: none")
	Wing(sm, smFloors, "blizzard", 4, "Scarlet Monastery - Cathedral")
	local cathedral = 0
	for _, pin in ipairs(ns.Pins.ours) do
		if pin:IsShown() then
			cathedral = cathedral + 1
			Check(pin.inst.name == "Scarlet Monastery - Cathedral", "the Cathedral's floor: its bosses")
		end
	end
	Check(cathedral == 2, "both of them")
	view.bossPins, view.page = nil, nil
	Mock.RunTimers()
	-- (OpenMap's pin names: English, or the game's in the player's language, any case)
	local Named = ns.Pins.BossNamed
	Check(Named("INTERROGATOR VISHAS", graveyard) == vishas and Named(ns.BossName(thalnos), graveyard) == thalnos,
		"OpenMap's names found in either language")
	Check(Named("Trash", graveyard) == nil and Named("Herod", graveyard) == nil and Named(nil, graveyard) == nil,
		"and only the wing's bosses")
end)()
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
Embedded(false, "and OpenMap's own list back")

-- the game's own dungeon maps (OpenMap's callback)
Mock.Call(om.callbacks.OpenMap_DungeonMapShown, { mapID = 1, instances = { { name = "Scholomance", minLevel = 58, maxLevel = 60 } } })
Mock.Call(om.callbacks.OpenMap_DungeonMapHidden)

if Mock.looksChanged then
	Mock.Call(Mock.looksChanged)
end
Mock.RunTimers()

-- the new raids (their bosses from hotfixes) and the player's own loot windows (Drops.lua)
local raids = {}
for _, inst in ipairs(ns.Instances) do
	raids[inst.map] = inst
end
local barrow, hyjal = raids[3052], raids[2981]
Check(barrow and barrow.raid and #barrow.bosses >= 5 and hyjal and hyjal.raid and #hyjal.bosses >= 13, "the new raids from hotfixes")
local bossOf, byNpc = {}, {}
for _, inst in ipairs({ barrow, hyjal }) do
	for _, boss in ipairs(inst.bosses) do
		if boss.enc then
			bossOf[boss.enc] = boss
		elseif boss.npc then
			byNpc[boss.npc[1]] = boss
		end
	end
end
local function has(boss, item)
	for i = 1, #(boss and boss.loot or {}), 2 do
		if boss.loot[i] == item then
			return true
		end
	end
	return false
end
local chill, ameth, bandalar, sonya, gloom = bossOf[3491], bossOf[3484], bossOf[3337], bossOf[3490], bossOf[3488]
-- (what AllTheThings lists for them: no one has seen them die yet)
Check(has(bandalar, 278202) and #bandalar.loot >= 30, "Bandalar's loot from AllTheThings: Dreampiercer")
local wildKing = bossOf[3349]
-- (Amalgamation Splitter: the server refused it until client build 71427)
Check(wildKing and has(wildKing, 278427) and has(wildKing, 280207), "the Wild King's loot from AllTheThings")
-- (the classic game's world drops, Elder Wizard's Mantle and the like: on a boss only once players saw
-- them drop there three times, not for the one or two that fell by luck)
local worldDrops = { [13013] = true, [13008] = true, [13118] = true, [10220] = true, [10267] = true, [12016] = true, [10378] = true }
for _, inst in ipairs(ns.Instances) do
	for _, boss in ipairs(inst.bosses) do
		for i = 1, #(boss.loot or {}), 2 do
			local item, chance = boss.loot[i], boss.loot[i + 1]
			Check(not (worldDrops[item] and chance > 0 and chance * (boss.seen or 0) < 250),
				"a world drop seen once or twice on " .. tostring(boss.name) .. ": " .. item)
		end
	end
end
Check(ameth and ameth.npc and ameth.npc[1] == 259907 and #ameth.loot >= 20, "a hotfixed boss: its creature and loot")
-- (an encounter the client's tables gained in build 71427, its loot still AllTheThings')
local khalith = bossOf[3489]
Check(khalith and khalith.npc and khalith.npc[1] == 259902 and khalith.name == "Khalith the Dreadspinner"
	and has(khalith, 278934),
	"a boss AllTheThings lists, now one of the client's encounters too")
-- (Hyjal's thirteen bosses and its trash; its Shared loot aside, there only while some has no known boss)
do
	local hyjalLists = 0
	for _, boss in ipairs(hyjal.bosses) do
		hyjalLists = hyjalLists + (boss.shared and 0 or 1)
	end
	Check(hyjalLists == 14 and #barrow.bosses >= 7, "no boss twice: " .. hyjalLists .. ", " .. #barrow.bosses)
	-- (raid bosses whose loot is in a chest, which AllTheThings lists apart from them: RAID_CHESTS)
	local dellynar, sonya = bossOf[3487], bossOf[3490]
	Check(dellynar and has(dellynar, 278971) and has(dellynar, 278943) and has(dellynar, 278940),
		"Del'lynar's loot, out of Del'lynar's Effects")
	Check(sonya and has(sonya, 278957) and has(sonya, 269027) and not has(sonya, 278943),
		"Sonya Darkhallow's loot, out of the Cache of the Warden")
end
-- (the trash's loot AtlasLoot lists and few have seen drop: Rootsilk Cuffs, Barrow Bastion)
do
	local trash
	for _, boss in ipairs(barrow.bosses) do
		if boss.trash then
			trash = boss
		end
	end
	Check(has(trash, 279511) and has(trash, 279512) and has(trash, 278992), "The Barrow Deeps' trash loot from AtlasLoot")
end
-- (Hyjal's loot AtlasLoot gives no boss for in its Shared loot, until a source says whose it is; none of
-- it a boss's too)
do
	local shared
	for _, boss in ipairs(hyjal.bosses) do
		shared = boss.shared and boss or shared
	end
	for _, item in ipairs({ 278223, 280211, 278407, 278544 }) do
		local lists = 0
		for _, boss in ipairs(hyjal.bosses) do
			lists = lists + (has(boss, item) and 1 or 0)
		end
		Check(lists == 1, "Hyjal's " .. item .. " in one list, of a boss or the Shared loot: " .. lists)
	end
	Check(not shared or #shared.loot > 0, "Hyjal's Shared loot isn't an empty list")
	-- (AllTheThings has Basaltus and what he and Vaelorian drop under the Council of Thorns: ATT_MOVED)
	local battalion, council = bossOf[3339], bossOf[3347]
	local function fights(boss, npc)
		for _, id in ipairs(boss.npc or {}) do
			if id == npc then
				return true
			end
		end
		return false
	end
	Check(has(battalion, 278259) and has(battalion, 278269) and not has(council, 278259) and not has(council, 278269)
		and fights(battalion, 250080) and not fights(council, 250080),
		"Basaltus and his loot in the Time-Lost Battalion")
end
-- a dungeon's common loot in its Shared loot, off each boss (The Shaper's Terrace's rare beasts share one set);
-- a boss's own loot that another creature of its encounter drops stays on the boss
do
	local shared, kingOp, guardians
	for _, boss in ipairs(raids[3001] and raids[3001].bosses or {}) do
		if boss.shared then
			shared = boss
		elseif boss.name == "King Op" then
			kingOp = boss
		end
	end
	Check(has(shared, 280026) and kingOp and #kingOp.loot == 0 and kingOp.inShared, "a set several bosses share: in the Shared loot")
	for _, boss in ipairs(raids[2970] and raids[2970].bosses or {}) do
		if boss.enc == 3478 then
			guardians = boss
		end
	end
	Check(has(guardians, 274606), "a boss's own loot, off the trash")
	local all = {}
	for _, boss in ipairs(raids[3001] and raids[3001].bosses or {}) do
		for i = 1, #boss.loot, 2 do
			Check(not all[boss.loot[i]], "an item listed once in a dungeon: " .. boss.loot[i])
			all[boss.loot[i]] = true
		end
	end
end
-- the Shared loot's items on none of the wing's bosses, rares or trash (a chest keeps its own list)
for _, inst in ipairs(ns.Instances) do
	local common = {}
	for _, boss in ipairs(inst.bosses) do
		if boss.shared then
			for i = 1, #boss.loot, 2 do
				common[boss.loot[i]] = true
			end
		end
	end
	for _, boss in ipairs(inst.bosses) do
		if not boss.shared and not boss.chest and not inst.world then
			for i = 1, #boss.loot, 2 do
				Check(not common[boss.loot[i]], "in the Shared loot and on " .. boss.name .. " too: " .. boss.loot[i])
			end
		end
	end
end
-- every boss of every dungeon: a name, its encounter or creature, its loot table and its place on
-- the dungeon's map. The few no source has yet are listed below by name: any other boss without them
-- fails, and so does a listed one once it has its place (take it off the list then). A listed one with
-- loot by now passes: see the loot check below.
do
	-- (OpenMap has no place for them, and EG Link's fights fall on no floor whose frame is known, or on
	-- floors one over another with no placed boss near them)
	local unplaced = {
		-- (and the creatures AtlasLoot lists loot for: summoned ones, those no one has seen fought
		-- here yet, and those fought on more than one floor)
		[90] = { "Techbot" },
		[2999] = { "Lordaeron Captain" },
		[3001] = { "King Op" },
	}
	-- (nobody has seen them die yet, and AllTheThings lists nothing for them)
	local lootless = {
		[2959] = { "Mana Wraith" },
	}
	local function Keys(lists)
		local set = {}
		for map, names in pairs(lists) do
			for _, name in ipairs(names) do
				set[map .. "|" .. name] = true
			end
		end
		return set
	end
	unplaced, lootless = Keys(unplaced), Keys(lootless)
	local seen = {}
	-- (the classic raids WoW Forever hasn't opened: Molten Core, Blackwing Lair, Zul'Gurub, Ahn'Qiraj's two, Naxxramas)
	local closed = { [409] = true, [469] = true, [309] = true, [509] = true, [531] = true, [533] = true }
	local bosses, placed = 0, 0
	for _, inst in ipairs(ns.Instances) do
		Check(not closed[inst.map], "a raid WoW Forever hasn't opened isn't listed: " .. inst.name)
		local floors = not inst.world and #(inst.floors or {}) > 0 and ns.DungeonMaps[inst.map]
		local places = ns.BossPlaces[inst.map] or {}
		local own = {}
		for _, index in ipairs(inst.floors or {}) do
			own[index] = true
		end
		for _, boss in ipairs(inst.bosses) do
			if not (boss.trash or boss.shared or boss.rare or boss.chest) then
				bosses = bosses + 1
				local name = tostring(boss.name)
				local key = inst.map .. "|" .. name
				local what = inst.name .. ", " .. name
				seen[key] = true
				Check(type(boss.name) == "string" and boss.name ~= "", "a boss with a name in " .. inst.name)
				Check(boss.enc or boss.npc or inst.world, "a boss is an encounter or a creature: " .. what)
				local loot = #(boss.loot or {}) > 0 or boss.inShared
				-- (a listed one may have loot by now: the Library data workflow tests the data it rebuilt, ahead
				-- of the list, and failed on Del'lynar Songwood's from AllTheThings; off the list once the
				-- committed data has it)
				Check(loot or lootless[key], "a boss's loot table (or its loot in the Shared loot): " .. what)
				if floors then
					local place = places[boss.name]
					if unplaced[key] then
						Check(not place, "a boss with a place now: take it off the test's list: " .. what)
					else
						Check(place, "a boss's place on its dungeon's map: " .. what)
					end
					if place and not unplaced[key] then
						placed = placed + 1
						Check(floors[place[1]] and own[place[1]], "a boss's place on one of its wing's floors: " .. what)
						Check(place[2] >= 0 and place[2] <= 1 and place[3] >= 0 and place[3] <= 1,
							"a boss's place within the floor's picture: " .. what)
					end
				end
			end
		end
	end
	for key in pairs(unplaced) do
		Check(seen[key], "a boss the test lists without a place is one of the data's: " .. key)
	end
	for key in pairs(lootless) do
		Check(seen[key], "a boss the test lists without loot is one of the data's: " .. key)
	end
	Check(bosses >= 260 and placed >= 200, ("the bosses and their places: %d, %d placed"):format(bosses, placed))
end
-- WoW Forever's own items on classic bosses, as Questie's players saw them drop (no chance known)
do
	local ironaya
	for _, boss in ipairs(raids[70] and raids[70].bosses or {}) do
		if boss.name == "Ironaya" then
			ironaya = boss
		end
	end
	Check(has(ironaya, 274484), "Questie's traces: Ironaya's Axe of Inevitable Ruin")
end
-- (the new raids' names in the client's own tables since build 71427: German ones too)
Check(ns.BossName(chill) == (({ ruRU = "Хладовой", deDE = "Frostheuler" })[locale] or "Chillhowl"),
	"a hotfixed boss EG Link named: " .. ns.BossName(chill))
-- (the hotfixes in English from raidbots' cache, in Russian from the game's: each language's name)
Check(not bandalar.lang and ns.BossName(bandalar) == (({ ruRU = "Бандалар", deDE = "Bandalar, Hüter des Gipfels" })[locale]
	or "Bandalar"),
	"a raid boss by the name players call it: " .. ns.BossName(bandalar))
Check(ns.BossName(sonya) == (locale == "ruRU" and "Соня Священная Тьма" or "Sonya Darkhallow"),
	"the encounter name in the client locale")
local sonyaBase = #sonya.loot
Check(sonyaBase >= 14 and sonya.npc[1] == 259912, "Sonya and her raid drops")
Check(#gloom.loot >= 12 and gloom.npc[1] == 259913, "hidden boss drops")
-- (its place on the map and the pins that name it: by the game's own name)
do
	local places, hyjal = ns.OwnPlaces[2981], nil
	for _, inst in ipairs(ns.Instances) do
		hyjal = inst.map == 2981 and inst or hyjal
	end
	Check(ns.BossPlace(places, bandalar), "Bandalar's place on the map, under the game's name")
	Check(ns.Pins.BossNamed("Bandalar, Summit Guardian", hyjal) == bandalar and ns.Pins.BossNamed("Bandalar", hyjal) == bandalar,
		"a pin by the game's name or ours")
	local anara = bossOf[3341]
	Check(anara.name == "Anara Chillwind" and anara.gameName == "Priestess of the Eclipse", "Anara, the game's Priestess of the Eclipse")
end
Check(#bossOf[3485].loot >= 22 and #bossOf[3485].npc >= 2, "one encounter for Ravus and Darlissa")

-- secret values (in an instance or a fight): a tooltip's name, a boss frame's unit, a loot source
Mock.secrets["Creature 777001"] = true
Check(ns.NPCName(777001, "Fallback") == "Fallback", "a secret creature name: the fallback stands in")
Mock.secrets["Creature 777001"] = nil
Check(ns.NPCName(777001, "Fallback") == "Creature 777001", "the game's name once it is readable again")
do
	local secret = "Creature-0-1-3052-4-777002-0000A"
	Mock.secrets[secret] = true
	Mock.FireEvent("ENCOUNTER_START", 3490, "Соня Священная Тьма", 243, 10)
	Mock.bossUnits = { secret }
	Mock.FireEvent("INSTANCE_ENCOUNTER_ENGAGE_UNIT")
	Mock.FireEvent("ENCOUNTER_END", 3490, "Соня Священная Тьма", 243, 10, 0)
	Mock.bossUnits = {}
	Check(ns.db.bossNpc[777002] == nil, "a secret boss unit isn't learnt")
	Mock.loot = { { item = 280001, quality = 4, sources = { secret } } }
	Mock.FireEvent("LOOT_OPENED")
	Mock.loot = {}
	Mock.RunTimers()
	Check(ns.db.looted[secret] == nil and #sonya.loot == sonyaBase, "a secret loot source is left out")
	Mock.secrets[secret] = nil
end

local corpse = "Creature-0-1-3052-4-999001-0000A"
Mock.FireEvent("ENCOUNTER_START", 3490, "Соня Священная Тьма", 243, 10)
Mock.bossUnits = { corpse }
Mock.FireEvent("INSTANCE_ENCOUNTER_ENGAGE_UNIT")
Mock.FireEvent("ENCOUNTER_END", 3490, "Соня Священная Тьма", 243, 10, 1)
Mock.bossUnits = {}
Check(ns.db.bossNpc[999001] == 3490, "the boss frame's creature learnt for its encounter")
Mock.loot = {
	{ item = 280001, quality = 4, sources = { corpse } },
	{ item = 280002, quality = 3, sources = { corpse } },
	{ sources = { corpse } },   -- (money)
	{ item = 2589, quality = 1, sources = { "Creature-0-1-3052-4-12345-0000B" } },   -- (trash, AoE loot)
}
Mock.FireEvent("LOOT_OPENED")
Mock.FireEvent("LOOT_OPENED")   -- (the same corpse again)
Mock.RunTimers()
local rec = ns.db.drops[3490]
Check(rec and rec.w == 1 and rec.i[280001] == 1 and rec.i[280002] == 1, "a corpse counts once")
Check(not ns.db.drops.n12345, "trash isn't a boss")
Check(#sonya.loot == sonyaBase + 4 and sonya.loot[sonyaBase + 2] == 100 and sonya.own and sonya.own[280001] and sonya.ownSeen == 1, "the boss's loot: what the player saw")
local sources = ns.Views.Sources(280001)
Check(sources and sources[1].boss == sonya, "the item's source: that boss")

Mock.loot = { { item = 280001, quality = 4, sources = { "Creature-0-1-3052-4-999001-0000F" } } }
Mock.FireEvent("LOOT_OPENED")
Mock.RunTimers()
Check(rec.w == 2 and sonya.loot[sonyaBase + 1] == 280001 and sonya.loot[sonyaBase + 2] == 100 and sonya.loot[sonyaBase + 4] == 50, "chances over the player's windows")

-- a starred item in the loot or in a roll: said once, and not with the setting off
do
	local kept, printed, print = ns.db.favorites, {}, ns.Print
	ns.Print = function(text) printed[#printed + 1] = text end
	ns.db.favorites = { [280001] = true }
	Mock.loot = { { item = 280001, quality = 4, sources = {} }, { item = 280002, quality = 3, sources = {} } }
	Mock.FireEvent("LOOT_OPENED")
	Mock.FireEvent("LOOT_OPENED")
	Check(#printed == 1 and printed[1]:find("item:280001", 1, true), "a favorite in the loot is said once")
	Mock.now = Mock.now + 60
	local rolled
	GetLootRollItemLink = function() return rolled end
	rolled = GetLootSlotLink(2)
	Mock.FireEvent("START_LOOT_ROLL", 1, 60000)
	Check(#printed == 1, "a roll for another item isn't")
	rolled = GetLootSlotLink(1)
	Mock.FireEvent("START_LOOT_ROLL", 2, 60000)
	Check(#printed == 2 and printed[2] == ns.L["Roll for a favorite: %s"]:format(rolled), "a roll for a favorite")
	Mock.now = Mock.now + 60
	Mock.secrets[rolled] = true
	Mock.FireEvent("START_LOOT_ROLL", 3, 60000)
	Mock.secrets[rolled] = nil
	ns.db.favoriteAlert = false
	Mock.FireEvent("START_LOOT_ROLL", 4, 60000)
	Check(#printed == 2, "not a secret one, nor with the setting off")
	ns.db.favoriteAlert = true
	ns.db.favorites, ns.Print = kept, print
	Mock.loot = {}
end

-- a chest a moment after a boss with no creature counts for it; a herb or a late chest doesn't
-- (simulate a new encounter before its creature has been identified: false, as a record reads the
-- library's field where it has none of its own)
local knownNPC = rawget(gloom, "npc")
gloom.npc = false
Mock.FireEvent("ENCOUNTER_END", 3488, "x", 0, 10, 1)
Mock.loot = { { item = 280010, quality = 4, sources = { "GameObject-0-1-3052-4-500000-0000C" } } }
Mock.FireEvent("LOOT_OPENED")
Mock.loot = { { item = 2447, quality = 1, sources = { "GameObject-0-1-3052-4-1617-0000D" } } }
Mock.FireEvent("LOOT_OPENED")
Mock.now = Mock.now + 600
Mock.loot = { { item = 280011, quality = 4, sources = { "GameObject-0-1-3052-4-500001-0000E" } } }
Mock.FireEvent("LOOT_OPENED")
Mock.RunTimers()
gloom.npc = knownNPC
rec = ns.db.drops[3488]
Check(rec and rec.w == 1 and rec.i[280010] == 1 and not rec.i[2447] and not rec.i[280011], "a boss's chest, not a herb or a later one")
Check(gloom.own and gloom.own[280010], "the chest's loot on the boss")

-- the views show it: the raid's loot, its own rows and its bosses hovered (each boss chosen in turn)
local own = 0
local view = frame.instance
view:SetInstance(barrow)
view:SetTab("loot")
for _, boss in ipairs(barrow.bosses) do
	view:FocusBoss(boss)
	Check(view:Chosen() == boss and view.tab == "loot", "a boss chosen shows its loot")
	for _, entry in ipairs(view:LootEntries()) do
		if entry.own or entry.boss == sonya then
			Mock.Call(entry.onEnter, entry, fakeRow)
			own = own + (entry.own and 1 or 0)
			GameTooltip:Hide()
		end
	end
end
Check(own == 3, "the player's own loot in the raid's table, marked as theirs: " .. own)
Mock.loot = {}

-- WoW Forever's own dungeons: the maps OpenMap ships, when it's installed, with who drew them
do
	local mapped, without = 0, {}
	for _, inst in ipairs(ns.Instances) do
		local all = ns.DungeonMaps[inst.map]
		local has = false
		for _, index in ipairs(inst.floors or {}) do
			local floor = all and all[index]
			Check(floor and #floor.tiles == 12, "a floor of " .. inst.name .. " with its 12 tiles")
			has = has or floor ~= nil
			if floor and floor.openmap then
				for _, tile in ipairs(floor.tiles) do
					Check(type(tile) == "string" and tile:find("^Interface\\AddOns\\OpenMap\\Media\\Textures\\Forever\\") ~= nil,
						"OpenMap's tiles are its textures' paths")
				end
			elseif floor then
				for _, tile in ipairs(floor.tiles) do
					Check(type(tile) == "number", "the game's tiles are file IDs")
				end
				-- (WoW Forever's client draws them green: the picture is in the addon's folder)
				Check(floor.art == inst.map .. "_" .. index, "a floor of " .. inst.name .. ": its picture in Media/Maps")
			end
		end
		if has then
			mapped = mapped + 1
		else
			without[#without + 1] = inst.map
		end
	end
	-- (no map but the addon's own: Alcaz Prison, Hyjal Summit, the Barrow Deeps)
	Check(mapped >= 34 and #without <= 3, ("a map for nearly every dungeon: %d, %d without"):format(mapped, #without))
	local dalaran
	for _, inst in ipairs(ns.Instances) do
		if inst.map == 2959 then
			dalaran = inst
		end
	end
	Check(dalaran ~= nil, "the City of Dalaran")
	local map = frame.instance.map
	map:SetInstance(dalaran)
	Check(#map.floors == 2 and map.page:IsShown() and not map.empty:IsShown(), "Dalaran's map: OpenMap's two floors")
	Check((map.credit:GetText() or ""):find("Santiago Reyes", 1, true) ~= nil, "who drew it under the map")
	map:ShowFloor(2)
	Check(map.index == 2 and (map.credit:GetText() or "") ~= "", "the other floor: drawn by him too")
	-- the floors: a list to choose from, each with how many bosses it has
	local items = map.floorList.items
	Check(map.floorList:IsShown() and not map.floorName:IsShown() and #items == 2, "two floors: the list of them")
	Check(items[2].chosen() and not items[1].chosen() and items[2].text:find("%(%d+%)") ~= nil, "the shown one is chosen: " .. items[2].text)
	items[1].click()
	Check(map.index == 1 and map.floorList.items[1].chosen(), "a floor chosen in the list: the map turns to it")
	-- without OpenMap: the addon's own map, with the bosses fought there
	Mock.installed.OpenMap = false
	map:SetInstance(dalaran)
	Check(#map.floors == 1 and map.page:IsShown() and not map.empty:IsShown() and map.shownPins >= 8,
		"no OpenMap: the addon's own map, " .. tostring(map.shownPins) .. " bosses on it")
	Check(map.tiles[1]:GetTexture() == "Interface\\AddOns\\dLootTable\\Media\\Maps\\own_2959_1", "its picture")
	Check(not map.floorList:IsShown() and map.floorName:IsShown() and map.floorName:GetText() == ns.InstanceName(dalaran),
		"one floor: its name, no list")
	Check(map.credit:GetText() == ns.L["The game has no map of this dungeon. OpenMap has one: install it to see it here."],
		"and it says OpenMap has one")
	Mock.installed.OpenMap = true
	-- every dungeon has a map; the addon's own ones: their pictures there, their bosses within them
	for _, inst in ipairs(ns.Instances) do
		if not inst.world then
			map:SetInstance(inst)
			Check(#map.floors > 0 and map.page:IsShown(), "a map: " .. inst.name)
			for _, boss in ipairs(inst.bosses) do
				local place = (ns.OwnPlaces[inst.map] or {})[boss.name]
				if place then
					Check(ns.OwnMaps[inst.map][place[1]] and place[2] > 0 and place[2] < 1 and place[3] > 0 and place[3] < 1,
						"on the addon's own map: " .. boss.name)
				end
				Check(ns.MapView.HasPlace(inst, boss) == map:ShowBoss(boss), "shown where its row says: " .. boss.name)
			end
		end
	end
	for id, floors in pairs(ns.OwnMaps) do
		for _, floor in ipairs(floors) do
			local file = io.open("Media/Maps/" .. floor.art .. ".blp", "rb")
			Check(file ~= nil, "the picture of map " .. id .. ": " .. floor.art)
			if file then
				file:close()
			end
		end
	end
	-- (OpenMap's maps of Blackmaw Hold don't have three of its bosses: the sketch after them does)
	local blackmaw, alcaz
	for _, inst in ipairs(ns.Instances) do
		blackmaw = inst.map == 2974 and inst or blackmaw
		alcaz = inst.map == 2994 and inst or alcaz
	end
	map:SetInstance(blackmaw)
	Check(#map.floors == 7 and map.floors[7] == "own1" and map.index < 7, "Blackmaw Hold: its six floors, then the sketch")
	for _, boss in ipairs(blackmaw.bosses) do
		if boss.name == "Sabella No-Eyes" then
			Check(map:ShowBoss(boss) and map.index == 7, "a boss only the sketch has: the map turns to it")
		end
	end
	map:SetInstance(alcaz)
	Check(map.shownPins == 5 and map.credit:GetText() == ns.L["Drawn from where players fought: the game has no map of it."],
		"Alcaz Prison: a sketch that says so, its five bosses on it")
	-- (The Barrow Deeps, from a player's screenshots: two floors, one over the other)
	map:SetInstance(barrow)
	local here = {}
	for _, boss in ipairs(barrow.bosses) do
		if map:ShowBoss(boss) then
			here[map.index] = (here[map.index] or 0) + 1
		end
	end
	Check(#map.floors == 2 and here[1] == 5 and here[2] == 3 and (map.credit:GetText() or "") == "",
		"The Barrow Deeps: the caverns with five bosses, the prison under them with three")
	Mock.areas = { [17181] = "Темница Вор'данар" }
	map:SetInstance(barrow)
	local first, second = map.floorList.items[1].text, map.floorList.items[2].text
	Check(first:find("^Shimmering Cavern  .*%(5%)") and second:find("^Темница Вор'данар  .*%(3%)"),
		"its floors by the client's names of their zones: " .. first .. ", " .. second)
	Mock.areas = nil
	map:SetInstance(deadmines)
	Check(#map.floors > 0 and (map.credit:GetText() or "") == "", "the game's own map: there without OpenMap, nobody credited")
	local art = ns.DungeonMaps[deadmines.map][map.floors[map.index]].art
	Check(map.tiles[1]:GetTexture() == "Interface\\AddOns\\dLootTable\\Media\\Maps\\" .. art and map.tiles[1]:IsShown()
		and not map.tiles[2]:IsShown(), "drawn from its picture in the addon's folder, one texture")
	Mock.installed.OpenMap = true
	map:SetInstance(dalaran)
	Check(#map.floors == 2, "OpenMap back: its map back")

	-- a boss shown on the map: its own floor
	local west
	for _, inst in ipairs(ns.Instances) do
		if inst.map == 429 and #(inst.floors or {}) > 1 then
			west = west or inst
		end
	end
	map:SetInstance(west)
	local places = ns.BossPlaces[429]
	local far
	for _, boss in ipairs(west.bosses) do
		local place = places[boss.name]
		if place and place[1] ~= map.floors[map.index] then
			far = far or boss
		end
	end
	Check(far ~= nil and map:ShowBoss(far) and map.floors[map.index] == places[far.name][1],
		"a boss on another floor: the map turns to it")
	Check(not map:ShowBoss({ name = "Nobody", loot = {} }), "a boss the map has no place for: it stays")
	local pin = map.pins[1]
	Check(pin and type(pin.portrait.__mask) == "table" and type(pin.ring.__mask) == "table",
		"a pin's portrait and ring round, each under a mask texture of its own")

	-- Dire Maul's tribute: a chest after King Gordok, its loot the classic table's
	local north
	for _, inst in ipairs(ns.Instances) do
		if inst.map == 429 and inst.floors and inst.floors[1] == 1 and #inst.floors == 1 then
			north = inst
		end
	end
	local gordok, tribute
	for i, boss in ipairs(north and north.bosses or {}) do
		if boss.chest then
			tribute = boss
			gordok = north.bosses[i - 1]
		end
	end
	Check(tribute ~= nil and gordok and gordok.name == "King Gordok" and #tribute.loot >= 20,
		"the tribute run's chest after King Gordok, with its loot")
	Check(tribute and ns.BossName(tribute) == ns.L["Tribute run"], "named in the player's language")
end

------------------------------------------------------------------------
-- The loot as AtlasLoot and NeedRoll show it
------------------------------------------------------------------------

local Views, Widgets = ns.Views, ns.Widgets

-- the boss column: "All loot" first, then the bosses, the chosen one marked; a click chooses
local deadKey = ns.InstanceKey(deadmines)
Browser:Open("dungeons", deadKey)
Mock.RunTimers()
view:SetTab("loot")
Check(view.bosses and view.bosses.scroll:IsShown(), "the bosses beside the loot")
local bossRows = view.bosses.entries
Check(bossRows[1].text == ns.L["All loot"] and bossRows[1].onClick, "\"All loot\" heads the boss column")
Check(#bossRows == #deadmines.bosses + 1, "a row for every boss")
local chosenBoss = deadmines.bosses[2]
Mock.Call(bossRows[3].onClick, bossRows[3], "LeftButton", fakeRow)
Check(view:Chosen() == chosenBoss and view.bosses.entries[3].selected and not view.bosses.entries[1].selected, "a boss clicked: chosen, marked")
Check(view.list.entries[1].boss == chosenBoss, "its name heads its loot")
-- its loot: in the groups, each under its header, as cells
local groupNames = {}
for _, def in ipairs(Views.GROUPS) do
	groupNames[def[2]] = def[1]
end
local function Groups(entries)
	local found, cells, current = {}, 0, nil
	for _, entry in ipairs(entries) do
		if entry.kind == "header" then
			current = groupNames[entry.text]
			Check(current ~= nil, "a group header: " .. tostring(entry.text))
			found[#found + 1] = current
		elseif entry.item then
			Check(entry.cell and entry.sub2 ~= nil, "an item as a three-line cell")
			Check(Views.ItemGroup(entry.item) == current, "an item under its own group")
			cells = cells + 1
		end
	end
	return found, cells
end
local _, cells = Groups(view.list.entries)
Check(cells > 0, "the boss's loot in cells")
-- every boss's loot at once: each item once, the boss in its third line; more groups than one boss's
Mock.Call(bossRows[1].onClick, bossRows[1], "LeftButton", fakeRow)
Check(view:Chosen() ~= chosenBoss and view.bosses.entries[1].selected, "\"All loot\" chosen")
local allGroups, allCells = Groups(view.list.entries)
Check(#allGroups >= 3 and allCells >= cells, "all the loot, in its groups")
local order = {}
for i, def in ipairs(Views.GROUPS) do
	order[def[1]] = i
end
for i = 2, #allGroups do
	Check(order[allGroups[i]] > order[allGroups[i - 1]], "the groups in their order")
end
local seenItems = {}
for _, entry in ipairs(view.list.entries) do
	if entry.item then
		Check(not seenItems[entry.item], "each item once in all the loot")
		seenItems[entry.item] = true
	end
end
Poke(view.list, { "LeftButton" })
Poke(view.bosses, { "RightButton", "LeftButton" })
-- the grid: the cells side by side, as many columns as the width holds
local grid = Widgets.List(frame.content)
grid.scroll:SetWidth(620)
local gridRows = { { kind = "header", text = "Group" } }
for i = 1, 5 do
	gridRows[#gridRows + 1] = Views.ItemEntry(18800 + i)
end
gridRows[#gridRows + 1] = { kind = "header", text = "Next" }
gridRows[#gridRows + 1] = Views.ItemEntry(18810)
grid:SetEntries(gridRows)
Check(grid.columns == 2, "two columns in 620 pixels")
Check(gridRows[2]._x == 0 and gridRows[3]._x > 0 and gridRows[2]._y == gridRows[3]._y, "two cells side by side")
Check(gridRows[4]._x == 0 and gridRows[4]._y == gridRows[2]._y + gridRows[2]._h, "the third under the first")
Check(gridRows[7]._y == gridRows[6]._y + gridRows[6]._h and gridRows[8]._x == 0, "a header ends a line of cells")
grid.scroll:SetHeight(40)
grid:SetScroll(gridRows[4]._y + 3)
ns.db.gridLoot = nil
ns.Fire("Layout")
Check(grid.scroll:GetVerticalScroll() == gridRows[4]._y + 3, "table preserves the first visible item")
ns.db.gridLoot = true
ns.Fire("Layout")
Check(grid.scroll:GetVerticalScroll() == gridRows[4]._y + 3, "grid preserves the first visible item")
grid.scroll:SetWidth(300)
Check(grid.columns == 1 and gridRows[3]._x == 0, "one column when narrow")
grid.scroll:SetWidth(900)
Check(grid.columns == 3, "three at most")

-- the slot or category: a gold tag beside the chance, on the name's line, and the kind under the
-- name (the mock's items are of seven kinds, by id % 7)
local function OfKind(kind)
	return 7000000 + kind
end
local slotTag, slotKind = ns.ItemSlot(OfKind(0))
Check(slotTag == "Chest" and slotKind == "Cloth", "armour: its slot as the tag, its kind under the name")
slotTag, slotKind = ns.ItemSlot(OfKind(1))
Check(slotTag == "Main Hand" and slotKind == "Daggers", "a weapon: its hand as the tag, its kind under the name")
slotTag, slotKind = ns.ItemSlot(OfKind(3))
Check(slotTag == "Finger" and slotKind == "Armor", "a ring: its slot as the tag, and no \"Miscellaneous\"")
slotTag, slotKind = ns.ItemSlot(OfKind(5))
Check(slotTag == "Cloth" and slotKind == "Trade Goods", "a reagent: its category as the tag")
slotTag, slotKind = ns.ItemSlot(OfKind(4))
Check(slotTag == "Tailoring" and slotKind == "Recipe", "a recipe nobody's data has: its profession as the tag")
slotTag, slotKind = ns.ItemSlot(OfKind(2))
Check(slotTag == nil and slotKind == "Quest", "a quest item: no tag")
local tagged = Views.ItemEntry(OfKind(0), 12)
Check(tagged.tag == "Chest" and tagged.sub == "Cloth", "a cell: the slot as its tag, the kind under the name")
local narrow = Views.ItemEntry(OfKind(0), 12, { compact = true })
Check(narrow.tag == nil and narrow.sub == "Cloth / Chest", "narrow: no tag, \"Cloth / Chest\" under the name")
-- drawn: the tag left of the chance, the name ending before it; a long one cut short
local longTag = Views.ItemEntry(OfKind(1), 3)
longTag.tag = string.rep("x", 40)
grid.scroll:SetWidth(620)
grid:SetEntries({ tagged, longTag })
local taggedRow, longRow
for _, row in ipairs(grid.rows) do
	if row.entry == tagged then
		taggedRow = row
	elseif row.entry == longTag then
		longRow = row
	end
end
Check(taggedRow and taggedRow.tag:IsShown() and taggedRow.tag:GetText() == "Chest", "the tag drawn on its cell")
local _, tagX = taggedRow.tag:GetPoint(1)
local _, rightX = taggedRow.right:GetPoint(1)
local _, nameX = taggedRow.text:GetPoint(2)
Check(tagX and rightX and nameX and tagX < rightX and nameX <= tagX - taggedRow.tag:GetWidth(), "the tag left of the chance, the name ending before it")
Check(longRow and longRow.tag:GetWidth() <= 90, "a long tag cut short")
grid:SetEntries({ { kind = "header", text = "Group" }, Views.ItemEntry(OfKind(2), 5) })
for _, row in ipairs(grid.rows) do
	Check(not row.tag:IsShown(), "no tag on a header or a quest item")
end
grid:SetShown(false)

-- a recipe and the item it makes: each shows the other at its right end
local pattern, made
for _, prof in ipairs(ns.Professions) do
	for _, recipe in ipairs(prof.recipes) do
		-- (not one the mock calls a quest item: those go in the quest group)
		if recipe.r and recipe.i and not pattern and ns.ItemClass(recipe.r) ~= 12 then
			pattern, made = recipe, prof
		end
	end
end
Check(pattern ~= nil, "a recipe taught by an item")
local recipeCell = Views.ItemEntry(pattern.r)
Check(recipeCell.second and recipeCell.second.item == pattern.i, "a recipe's cell: the item it creates at its end")
Check(recipeCell.sub2:find(ns.ItemName(pattern.i), 1, true), "a recipe's cell: \"Creates\" and the item")
Check(recipeCell.tag == (ns.ItemSlot(pattern.i)), "a recipe's tag: what it makes")
Check(Views.ItemGroup(pattern.r) == "recipe", "a recipe in the recipes group")
local madeCell = Views.ItemEntry(pattern.i)
Check(madeCell.second and madeCell.second.item == pattern.r, "a made item's cell: its recipe at its end")
Check(madeCell.sub2:find(ns.SkillName(made), 1, true), "a made item's cell: who makes it")
local compactCell = Views.ItemEntry(pattern.r, nil, { compact = true })
Check(compactCell.sub2 == nil and compactCell.sub:find(ns.ItemName(pattern.i), 1, true), "narrow: what it creates on its second line")
for _, entry in ipairs({ recipeCell, madeCell }) do
	Mock.Call(entry.onEnter, entry, fakeRow)
	Mock.Call(entry.second.onEnter, entry, fakeRow)
	GameTooltip:Hide()
end
-- (its left click: the recipe's own page over its sub-section in the Professions tab; Back: that
-- list, the recipe in sight; the quality filter off, the recipe may make a plain item)
ns.db.minQuality = 0
Mock.Call(madeCell.second.onClick, madeCell, "LeftButton", fakeRow)
Mock.RunTimers()
Check(Browser.tab == "professions" and Browser.branch == made.id
	and Browser.key == made.id .. ":" .. Views.RecipeSection(pattern), "the recipe's profession opened, at the recipe's sub-section")
Check(Browser.recipes and #Browser.recipes == 1 and Browser.recipes[1].recipe == pattern
	and frame.page.title:GetText() == Views.SpellName(pattern.s), "the recipe's own page over it")
local sectionTitle = Browser.recipes[1].under
local backRow = frame.page.list.entries[1]
Check(backRow.onClick and sectionTitle and sectionTitle:find(ns.SkillName(made), 1, true)
	and backRow.text:find(sectionTitle, 1, true), "its first row: back to the sub-section's page")
Mock.Call(backRow.onClick, backRow, "LeftButton", fakeRow)
Mock.RunTimers()
Check(Browser.recipes == nil and frame.page.title:GetText() == sectionTitle, "Back: the sub-section's page again")
local recipeRow
for _, entry in ipairs(frame.page.list.entries) do
	if entry.recipe == pattern then
		recipeRow = entry
	end
end

Check(recipeRow and recipeRow.cell and recipeRow.second and frame.page.list.scroll:GetVerticalScroll() == math.min(recipeRow._y, frame.page.list:Range()), "the recipe in sight, its recipe item at its end")
local patternSection = Views.ProfessionSections(made).byKey[Views.RecipeSection(pattern)]
Check(patternSection and recipeRow.tag ~= patternSection.label, "in Professions too: a tag, but not the sub-section's name again")
Poke(frame.page.list, { "RightButton" })

------------------------------------------------------------------------
-- Sub-sections: every profession and faction, by slot or category
------------------------------------------------------------------------

ns.db.minQuality = 0
-- (the mock's items are of seven kinds by id % 7: chest armour, main-hand daggers, quest items,
-- rings, recipes, cloth; the order: slots as on the character window, weapons, materials, recipes, other)
Check(Views.ItemSection(OfKind(0)) == "chest" and Views.ItemSection(OfKind(1)) == "onehand"
	and Views.ItemSection(OfKind(2)) == "other" and Views.ItemSection(OfKind(3)) == "finger"
	and Views.ItemSection(OfKind(4)) == "c9.2" and Views.ItemSection(OfKind(5)) == "c7.5", "each item's sub-section")
Check(Views.RecipeSection({ s = 1, e = "INVTYPE_CHEST" }) == "chest" and Views.RecipeSection({ s = 1, e = "INVTYPE_ROBE" }) == "chest",
	"an enchantment goes with the slot it's for")
Check(Views.RecipeSection({ s = 1, e = "INVTYPE_WEAPON" }) == "weapon" and Views.RecipeSection({ s = 1, e = "INVTYPE_2HWEAPON" }) == "twohand",
	"an enchantment for any weapon: Weapons; for two-handers: Two-Hand")
Check(Views.RecipeSection({ s = 1 }) == "other", "an enchantment for nothing known: Other")
local enchants = 0
for _, prof in ipairs(ns.Professions) do
	for _, recipe in ipairs(prof.recipes) do
		if not recipe.i then
			enchants = enchants + 1
			Check(Views.RecipeSection(recipe) ~= "other", "every enchantment in the data has its slot: " .. recipe.s)
		end
	end
end
Check(enchants > 100, "the enchantments checked: " .. enchants)

local ORDER = { "chest", "finger", "onehand", "c7.5", "c9.2", "other" }
local function InOrder(sections)
	local at = 0
	for _, section in ipairs(sections.list) do
		local place
		for i, key in ipairs(ORDER) do
			if key == section.key then
				place = i
			end
		end
		if place then
			Check(place > at, "the sub-sections in their order: " .. section.key)
			at = place
		end
	end
end

-- The list on the left: an entry's sub-sections under it when it's open, folded otherwise.
local function NavRows()
	local rows = {}
	for _, entry in ipairs(NavList().entries) do
		rows[#rows + 1] = entry
	end
	return rows
end

local function Row(key)
	for _, entry in ipairs(NavRows()) do
		if entry.key == key then
			return entry
		end
	end
end

local function Children(key)
	local found, under = {}, false
	for _, entry in ipairs(NavRows()) do
		if entry.branch then
			under = entry.key == key
		elseif under and entry.key ~= nil then
			found[#found + 1] = entry
		end
	end
	return found
end

local function Click(entry)
	Mock.Call(entry.onClick, entry, "LeftButton", fakeRow)
	Mock.RunTimers()
end

-- An entry with sub-sections, opened: its first sub-section's page, the sub-sections under it with
-- their counts, every one opened in turn with only its own things on it.
-- PageThings(page entries) → the things of the page (recipes or item IDs); Of(thing) → its sub-section.
local function Walk(tab, owner, sections, total, PageThings, Of)
	Browser:SelectTab(tab)
	Check(Row(owner) and Row(owner).branch, tab .. ": an entry with sub-sections")
	-- (the walk starts on another entry's page)
	for _, entry in ipairs(NavRows()) do
		if entry.branch and entry.key ~= owner then
			Click(entry)
			break
		end
	end
	Check(Browser.branch ~= owner and Row(owner).folded and #Children(owner) == 0, tab .. ": folded, no sub-sections under it")
	Click(Row(owner))
	Check(Browser.branch == owner and Browser.open == owner, tab .. ": opened and unfolded")
	Check(Browser.key == owner .. ":" .. sections.list[1].key, tab .. ": its first sub-section's page")
	Check(not Row(owner).folded and not Row(owner).selected, tab .. ": unfolded, the page marked instead")
	local children = Children(owner)
	Check(#children == #sections.list, tab .. ": a row for each sub-section")
	local sum = 0
	for i, child in ipairs(children) do
		local section = sections.list[i]
		Check(child.key == owner .. ":" .. section.key and child.text == section.label and child.right == tostring(section.count),
			tab .. ": a sub-section's row, its name and count")
		Check(child.indent == 2 and child.icon ~= nil, tab .. ": a sub-section indented under its entry, with an icon")
		-- (an extra one, a profession's Sets, holds what the others hold too)
		sum = sum + (section.extra and 0 or section.count)
		Click(Row(child.key))
		Check(Browser.key == child.key and Row(child.key).selected, tab .. ": the sub-section opened and marked")
		Check(frame.page.title:GetText():find(section.title, 1, true) ~= nil, tab .. ": the page's title names it")
		local things = PageThings(frame.page.list.entries)
		Check(#things == section.count, tab .. ": all its things on its page (" .. #things .. " of " .. section.count .. ")")
		for _, thing in ipairs(things) do
			if section.extra then
				Check(thing.set ~= nil, tab .. ": the Sets page: pieces of sets only")
			else
				Check(Of(thing) == section.key, tab .. ": nothing of another sub-section on its page")
			end
		end
		for _, entry in ipairs(frame.page.list.entries) do
			Check(entry.kind == "header" or entry.kind == "text" or entry.tag == nil or entry.tag ~= section.label,
				tab .. ": no tag saying the sub-section's name again")
		end
		-- (every cell hovered and clicked, as the tabs' pages above)
		Poke(frame.page.list)
		Check(Browser.key == child.key, tab .. ": still on the sub-section after its cells' clicks")
	end
	Check(sum == total, tab .. ": the sub-sections hold everything once (" .. sum .. " of " .. total .. ")")
	InOrder(sections)
	-- folded with its page open: the entry marked; unfolded again at the same page
	local page = Browser.key
	Click(Row(owner))
	Check(Browser.open == nil and Browser.key == page and Row(owner).folded and Row(owner).selected, tab .. ": folded, the page kept, the entry marked")
	Click(Row(owner))
	Check(Browser.open == owner and Browser.key == page, tab .. ": unfolded again, the same page")
end

-- (once each: in Alchemy and Enchanting a recipe raising two stats is under both)
local function Recipes(entries)
	local found, seen = {}, {}
	for _, entry in ipairs(entries) do
		if entry.recipe and not seen[entry.recipe] then
			seen[entry.recipe] = true
			found[#found + 1] = entry.recipe
		end
	end
	return found
end

local function Items(entries)
	local found = {}
	for _, entry in ipairs(entries) do
		if entry.item and entry.cell then
			found[#found + 1] = entry.item
		end
	end
	return found
end

-- the factions come from LibForeverFactions (Libs/), as Factions.lua turns them into the views' records
do
	local lib = LibStub("LibForeverFactions-1.0", true)
	Check(lib and ns.FactionsVersion == lib.version, "the factions: LibForeverFactions' " .. tostring(lib and lib.version))
	local rewards = 0
	for _, faction in ipairs(lib.factions) do
		rewards = rewards + (faction.rewards and 1 or 0)
	end
	Check(#ns.Factions == rewards and #ns.Factions >= 25, "every faction whose standings reward something: " .. #ns.Factions)
	local standings, vendors, known = true, 0, 0
	for _, faction in ipairs(ns.Factions) do
		for i = 1, #faction.items, 2 do
			local standing = faction.items[i]
			standings = standings and standing >= 4 and standing <= 8 and type(faction.items[i + 1]) == "number"
		end
		for _, npc in ipairs(faction.vendors) do
			vendors = vendors + 1
			known = known + (ns.NPCs[npc] and 1 or 0)
		end
	end
	Check(standings, "their items under the standing each needs (4 Neutral .. 8 Exalted)")
	Check(vendors >= 20 and known >= vendors * 0.9, ("their quartermasters known: %d of %d"):format(known, vendors))
	Check(ns.FactionGroups[169] == "Steamwheedle Cartel" and ns.FactionGroups[891] and ns.FactionGroups[892] and not ns.FactionGroups[0],
		"their groups")
	local argent = { enUS = "Argent Dawn", ruRU = "Серебряный Рассвет", deDE = "Argentumdämmerung" }
	if argent[locale] then
		Check(ns.FactionName(529, "Argent Dawn") == argent[locale], "a faction's name in the game's language: " .. ns.FactionName(529, "Argent Dawn"))
	end
end

for _, prof in ipairs(ns.Professions) do
	Walk("professions", prof.id, Views.ProfessionSections(prof), #prof.recipes, Recipes, Views.RecipeSection)
end
-- (the player's side's factions and both sides': the other side's are left out of the list)
for _, faction in ipairs(ns.Factions) do
	if ns.FactionForMe(faction) then
		Walk("factions", faction.id, Views.FactionSections(faction), #faction.items / 2, Items, Views.ItemSection)
	end
end

-- on a slot's page, the armour a profession makes tagged with its kind (the mock's chests: Cloth)
local first, second = ns.Professions[1], ns.Professions[2]
local chests = 0
for _, prof in ipairs(ns.Professions) do
	if Views.ProfessionSections(prof).byKey.chest then
		Browser:Open("professions", prof.id .. ":chest")
		for _, entry in ipairs(frame.page.list.entries) do
			if entry.recipe and entry.recipe.i then
				Check(entry.tag == "Cloth", "a chest's tag on the Chest page: its kind")
				chests = chests + 1
			end
		end
	end
end
Check(chests > 0, "chests checked: " .. chests)
-- the faction's page: the item's slot isn't said again, its kind is under its name
local ringFaction
for _, faction in ipairs(ns.Factions) do
	ringFaction = ringFaction or (Views.FactionSections(faction).byKey.finger and faction)
end
Browser:Open("factions", ringFaction.id .. ":finger")
for _, entry in ipairs(Items(frame.page.list.entries)) do
	Check(ns.ItemSlot(entry) == "Finger", "only rings on the Finger page")
end
for _, entry in ipairs(frame.page.list.entries) do
	Check(not entry.cell or (entry.tag == nil and entry.sub == "Armor"), "a ring: no tag, its kind under its name")
end

-- one entry open at a time: another opened, the first folds
Browser:SelectTab("professions")
Click(Row(first.id))
if Browser.open ~= first.id then
	Click(Row(first.id))
end
Click(Row(second.id))
Check(Browser.open == second.id and Row(first.id).folded and #Children(first.id) == 0, "another entry opened: the first folds")
-- from a search, the open entry clicked: back at its page (not folded), the search gone
local secondPage = Browser.key
Browser:Search("dead")
Mock.RunTimers()
Check(Browser.searchText ~= nil, "searching")
Click(Row(second.id))
local secondTitle = Views.ProfessionSections(second).byKey[secondPage:match(":(.+)$")].title
Check(Browser.searchText == nil and Browser.open == second.id and Browser.key == secondPage
	and frame.page.title:GetText():find(secondTitle, 1, true) ~= nil, "from a search: the entry's page again, unfolded")

-- the faction's quartermasters on each sub-section's page, above its items under their standings
local withVendors
for _, faction in ipairs(ns.Factions) do
	if #faction.vendors > 0 and #Views.FactionSections(faction).list > 1 and not withVendors then
		withVendors = faction
	end
end
Browser:Open("factions", withVendors.id .. ":" .. Views.FactionSections(withVendors).list[2].key)
Mock.RunTimers()
local pageEntries = frame.page.list.entries
Check(pageEntries[1].kind == "header" and pageEntries[1].text == ns.L["Quartermasters"], "the quartermasters on a sub-section's page")
Check(frame.page.info:GetText():find(tostring(Views.FactionSections(withVendors).list[2].count), 1, true) ~= nil, "how many items it has")

-- the quality filter: a sub-section's page shows only its items of that quality
local pageKey = withVendors.id .. ":" .. Views.FactionSections(withVendors).list[1].key
Browser:Open("factions", pageKey)
ns.db.minQuality = 4
Browser:Refresh()
for _, id in ipairs(Items(frame.page.list.entries)) do
	Check(ns.Quality(id) >= 4, "the quality filter on a sub-section's page")
end
Check(Browser.key == pageKey, "the same page under the filter")
ns.db.minQuality = 0
Browser:Refresh()

-- a search's item opens its faction at the item's sub-section, the item in sight
local sold = withVendors.items[#withVendors.items]
Browser:Open(ns.SourceTarget({ kind = "faction", faction = withVendors, standing = withVendors.items[#withVendors.items - 1], item = sold }))
Mock.RunTimers()
Check(Browser.tab == "factions" and Browser.key == withVendors.id .. ":" .. Views.ItemSection(sold), "a faction's item: its sub-section opened")
local soldRow
for _, entry in ipairs(frame.page.list.entries) do
	if entry.item == sold then
		soldRow = entry
	end
end
Check(soldRow and frame.page.list.scroll:GetVerticalScroll() == math.min(soldRow._y, frame.page.list:Range()), "the item in sight")
local fromSources = false
for _, source in ipairs(Views.Sources(sold)) do
	fromSources = fromSources or (source.kind == "faction" and source.item == sold)
end
Check(fromSources, "an item's faction source knows the item")

-- an enchantment found by the search: its profession at the enchantment's slot
local enchantProf, enchant
for _, prof in ipairs(ns.Professions) do
	for _, recipe in ipairs(prof.recipes) do
		if not recipe.i and not enchant then
			enchantProf, enchant = prof, recipe
		end
	end
end
Browser:Open("professions", enchantProf.id, nil, nil, enchant)
Mock.RunTimers()
Check(Browser.key == enchantProf.id .. ":" .. Views.RecipeSection(enchant), "an enchantment: its slot's sub-section opened")

-- what's saved: a sub-section kept; 1.0's (a profession's own key) opens its first; one the tab
-- doesn't have, the tab's first entry
Browser:SelectTab("factions")
Browser:SelectTab("professions")
Check(Browser.key == enchantProf.id .. ":" .. Views.RecipeSection(enchant), "the sub-section kept across tabs")
ns.db.selected.professions = second.id
Browser:SelectTab("professions")
Check(Browser.key == second.id .. ":" .. Views.ProfessionSections(second).list[1].key and Browser.open == second.id, "1.0's saved profession: its first sub-section")
ns.db.selected.professions = second.id .. ":nothing"
Browser:SelectTab("professions")
Check(Browser.key == second.id .. ":" .. Views.ProfessionSections(second).list[1].key, "a sub-section it no longer has: the first")
ns.db.selected.professions = 999999
Browser:SelectTab("professions")
Check(Browser.key == first.id .. ":" .. Views.ProfessionSections(first).list[1].key, "a profession it doesn't have: the first one's")
Check(not Browser:Known(nil) and not Browser:Known("x") and Browser:Known(first.id), "which keys the tab has")

-- the search: part of a name, any case, ё as е, accents off, the words in any order
Check(Widgets.Fold("Клинок ЁЖИКА") == "клинок ежика", "Cyrillic folded to lower case, ё as е")
Check(Widgets.Fold("ÉPÉE Äpfel ÇA") == "epee apfel ca", "Latin accents off")
Check(Widgets.Fold("|cffa335eeЩит|r") == "щит", "colour codes out")
Check(Widgets.Matches(Widgets.Fold("пламени ПЕРЧ"), "Огненные перчатки пламени"), "words in any order, any case")
Check(Widgets.Matches(Widgets.Fold("клин"), "Длинный Клинок"), "a part of a word")
Check(not Widgets.Matches(Widgets.Fold("клин меч"), "Длинный Клинок"), "every word has to be there")
Check(Widgets.Length("кл") == 2 and Widgets.Length("ab") == 2, "letters counted, not bytes")
Browser:Search("к")
Check(Browser.searchText == nil, "one Cyrillic letter is no search yet")
Browser:Search("Кл")
Check(Browser.searchText == "кл", "two are")
Browser:ClearSearch()
Browser:Search("spell")
Mock.RunTimers()
Poke(frame.page.list, { "LeftButton" })
Browser:ClearSearch()

------------------------------------------------------------------------
-- Every profession's pages by group: the sets its pieces of gear make up, bags by their slots, the
-- rest by what they're made to raise; a recipe's own page: what it makes, its reagents and their
-- prices (Auctionator, MasterCrafter Forever, vendors), where its recipe comes from
------------------------------------------------------------------------

ns.db.minQuality = 0
local L = ns.L
local function ProfessionOf(id)
	for _, prof in ipairs(ns.Professions) do
		if prof.id == id then
			return prof
		end
	end
end
local alchemy = ProfessionOf(171)

do
	-- the data: what they raise, in keys the views name, and how many of them, first, they're made
	-- for; the sets pieces of gear make up, bags' slots
	local raising, madeFor, pieces, bags = 0, 0, 0, 0
	for _, prof in ipairs(ns.Professions) do
		for _, recipe in ipairs(prof.recipes) do
			local resists = 0
			for _, key in ipairs(recipe.st or {}) do
				local label, place = Views.StatLabel(key)
				Check(place <= #Views.STATS and label ~= key, "a stat the views know: " .. key)
				resists = resists + (key:find("^res_") and 1 or 0)
			end
			Check(resists < 3, "three resistances or more: all resistances")
			Check(recipe.sm == nil or (recipe.st and recipe.sm >= 1 and recipe.sm < #recipe.st), "made for some of what it raises: not none, not all")
			raising = raising + (recipe.st and 1 or 0)
			madeFor = madeFor + (recipe.sm and 1 or 0)
			if recipe.set then
				pieces = pieces + 1
				Check(recipe.i and ns.ItemSets[recipe.set] and Views.SetName(recipe.set) ~= tostring(recipe.set), "a piece of a set with a name")
			end
			bags = bags + (recipe.sl and 1 or 0)
			Check(recipe.sl == nil or recipe.sl > 0, "a bag's slots")
		end
	end
	Check(raising > 1500 and madeFor > 500 and pieces > 40 and bags > 30,
		("most recipes raise something (%d; %d made for some of it), set pieces (%d), bags (%d)"):format(raising, madeFor, pieces, bags))
	Check(Views.StatsText({ st = { "int", "spi" } }) == L["Intellect"] .. ", " .. L["Spirit"] and Views.StatsText({}) == nil, "what a recipe raises, on a line")
	Check(select(2, Views.StatLabel("other")) > #Views.STATS and Views.StatLabel("other") == L["Other"], "Other: last")
	-- a piece of gear made for its biggest stats but stamina; a meal for its buff, not its eating
	local imperial
	for _, recipe in ipairs(ProfessionOf(164).recipes) do
		imperial = imperial or (recipe.i == 12422 and recipe)
	end
	Check(imperial and imperial.st[1] == "str" and imperial.st[2] == "sta" and imperial.sm == 1 and imperial.set == 321,
		"Imperial Plate Chest: Strength (and Stamina), of Imperial Plate")
	-- (the skill to learn a recipe: its recipe item's or its trainer's; this build's abilities say 1)
	local atOne, total = 0, 0
	for _, prof in ipairs(ns.Professions) do
		for _, recipe in ipairs(prof.recipes) do
			atOne = atOne + (recipe.k <= 1 and 1 or 0)
			total = total + 1
		end
	end
	Check(imperial.k > 200 and imperial.k <= imperial.y and atOne < total / 10, ("the skill to learn it (%d at 1 of %d)"):format(atOne, total))
	local meals = 0
	for _, recipe in ipairs(ProfessionOf(185).recipes) do
		for i = 1, recipe.sm or 0 do
			Check(recipe.st[i] ~= "hregen" and recipe.st[i] ~= "mregen", "a meal: its buff, not its eating")
		end
		meals = meals + (recipe.sm and 1 or 0)
	end
	Check(meals > 50, "meals with a buff: " .. meals)
	Check(Views.ProfessionSections(ProfessionOf(164)).list[1].key == "sets" and Views.ProfessionSections(alchemy).byKey.sets == nil,
		"the Sets sub-section first, where there are sets")

	-- every page: a header for each group (bags by slots, stats in the order of STATS, Other last; on the
	-- Sets page the sets by the skill of their first piece, a set's pieces from head to feet) with how
	-- many are under it, each recipe under every group it's in, once; a page that would be one group
	-- (a set aside) goes by skill
	local TIER_NAMES = { [L["Apprentice"]] = true, [L["Journeyman"]] = true, [L["Expert"]] = true, [L["Artisan"]] = true, [L["Master"]] = true }
	local grouped, byTier, setPages, slotPages = 0, 0, 0, 0
	for _, prof in ipairs(ns.Professions) do
		local profSections = Views.ProfessionSections(prof)
		for _, section in ipairs(profSections.list) do
			Browser:Open("professions", prof.id .. ":" .. section.key)
			Mock.RunTimers()
			local bySet = section.key == "sets"
			local place, count = {}, 0
			for _, recipe in ipairs(section.things) do
				for _, key in ipairs(Views.RecipeGroups(recipe, section)) do
					local label, groupOrder = Views.GroupLabel(key)
					if not place[label] then
						place[label] = bySet and recipe.k or groupOrder
						count = count + 1
					end
				end
			end
			local any = count >= (bySet and 1 or 2)
			local seen, last, header, under, slot, slots = {}, nil, nil, 0, nil, 0
			local function EndGroup()
				if header and any then
					Check(header.right == tostring(under), "a group's header: how many are under it")
				end
			end
			for _, entry in ipairs(frame.page.list.entries) do
				if entry.kind == "header" then
					EndGroup()
					header, under, slot = entry, 0, nil
					if any then
						Check(place[entry.text] and (last == nil or place[entry.text] >= last), "the groups in their order: " .. entry.text)
						last = place[entry.text]
						local size = not bySet and tonumber(entry.text:match("^%d+"))
						if size then
							Check(size > slots, "bags from the smallest")
							slots, slotPages = size, slotPages + 1
						end
					else
						Check(TIER_NAMES[entry.text], "one group: by skill (" .. entry.text .. ")")
					end
				elseif entry.recipe then
					under = under + 1
					seen[entry.recipe] = (seen[entry.recipe] or 0) + 1
					if any then
						local fits = false
						for _, key in ipairs(Views.RecipeGroups(entry.recipe, section)) do
							fits = fits or (Views.GroupLabel(key)) == header.text
						end
						Check(fits, "a recipe under a group it's in: " .. Views.SpellName(entry.recipe.s) .. " under " .. header.text)
					end
					if bySet then
						local slotOrder = profSections.byKey[Views.RecipeSection(entry.recipe)].order
						Check(slot == nil or slotOrder >= slot, "a set's pieces from head to feet")
						slot = slotOrder
					end
				end
			end
			EndGroup()
			for _, recipe in ipairs(section.things) do
				Check(seen[recipe] == (any and #Views.RecipeGroups(recipe, section) or 1), "every recipe there, under each of its groups once")
			end
			grouped = grouped + (any and 1 or 0)
			byTier = byTier + (any and 0 or 1)
			setPages = setPages + ((bySet and any) and 1 or 0)
		end
	end
	Check(grouped > 40 and byTier > 3 and setPages >= 3 and slotPages > 10,
		("pages by group (%d; Sets %d, bag headers %d) and by skill (%d)"):format(grouped, setPages, slotPages, byTier))
	Check(Views.GroupLabel("slots16") == L["%d slots"]:format(16) and select(2, Views.GroupLabel("slots16")) < select(2, Views.GroupLabel("str")),
		"bags by their slots, before any stat")
	Check(GetLocale() ~= "ruRU" or (ns.Names.set[321] ~= ns.ItemSets[321] and Views.SetName(321) == ns.Names.set[321]), "a set's name in the player's language")
	-- (on its slot's page, a piece of gear under its biggest stat only, not its stamina too)
	Browser:Open("professions", "164:" .. Views.RecipeSection(imperial))
	Mock.RunTimers()
	local lastHeader, times = nil, 0
	for _, entry in ipairs(frame.page.list.entries) do
		if entry.kind == "header" then
			lastHeader = entry.text
		elseif entry.recipe == imperial then
			times = times + 1
			Check(lastHeader == Views.StatLabel("str"), "Imperial Plate Chest under Strength")
		end
	end
	Check(times == 1, "Imperial Plate Chest on its page once")
end

-- the recipe items' sources: vendors, quests, creatures and chests, how many drop it in all last
local sourceKinds = {}
for recipeItem, list in pairs(ns.RecipeSources) do
	Check(ns.ItemNames[recipeItem] ~= nil, "a recipe item with a name: " .. recipeItem)
	for i, source in ipairs(list) do
		sourceKinds[source[1]] = (sourceKinds[source[1]] or 0) + 1
		Check(source[1] ~= "w" or i == #list, "a world drop's count last")
		Check(source[1] ~= "q" or ns.Quests[source[2]] ~= nil, "a quest that gives a recipe is in the data: " .. source[2])
		Check(Views.OriginText(source) ~= nil, "every source said in words")
	end
	Check(Views.OriginKind(recipeItem) ~= nil, "the first source in a word")
end
Check(sourceKinds.v and sourceKinds.q and sourceKinds.d and sourceKinds.o and sourceKinds.w, "every kind of source in the data")
local recipeItems, unknown = 0, 0
for _, prof in ipairs(ns.Professions) do
	for _, recipe in ipairs(prof.recipes) do
		if recipe.r then
			recipeItems = recipeItems + 1
			unknown = unknown + (ns.RecipeSources[recipe.r] and 0 or 1)
		end
		Check(not (recipe.a and (recipe.t or recipe.r)), "learnt with the skill: no trainer, no recipe item")
	end
end
Check(recipeItems > 1500 and unknown < recipeItems / 2, "recipes with their recipe item (" .. recipeItems .. "), most of them with its source (" .. unknown .. " not)")

-- what things cost: no price addon, then Auctionator, then MasterCrafter Forever
Check(Views.MoneyText(12345) == "1g 23s 45c" and Views.MoneyText(0) == "0c" and Views.MoneyText(10000) == "1g", "copper as gold, silver and copper")
Check(ns.Prices.SourceText("vendor") == L["vendor"] and ns.Prices.SourceText("auction", "Auctionator", 0) == L["%s, today"]:format("Auctionator")
	and ns.Prices.SourceText("auction", "MasterCrafter", 3) == L["%s, %d d. ago"]:format("MasterCrafter", 3)
	and ns.Prices.SourceText("auction", "Auctionator") == "Auctionator", "where a price is from, in words")

-- (an Alchemy recipe with a recipe item from a vendor whose place is known, and reagents vendors
-- sell and reagents they don't, some more than one)
local chosen
for _, recipe in ipairs(alchemy.recipes) do
	local from = recipe.r and ns.RecipeSources[recipe.r]
	local placed = false
	for _, source in ipairs(from or {}) do
		local ref = Views.OriginRef(source)
		placed = placed or (ref and select(2, ns.Place(ref)) ~= nil)
	end
	if not chosen and recipe.i and placed and recipe.re and #recipe.re >= 4 then
		local vendorSold, notSold, many = false, false, false
		for i = 1, #recipe.re, 2 do
			many = many or recipe.re[i + 1] > 1
			if ns.VendorPrices[recipe.re[i]] then
				vendorSold = true
			else
				notSold = true
			end
		end
		if vendorSold and notSold and many then
			chosen = recipe
		end
	end
end
Check(chosen ~= nil, "a recipe to price")

local function PageRows()
	return frame.page.list.entries
end
local function Under(heading)
	local found, inside = {}, false
	for _, entry in ipairs(PageRows()) do
		if entry.kind == "header" then
			inside = entry.text == heading
		elseif inside then
			found[#found + 1] = entry
		end
	end
	return found
end
local function HeaderOf(heading)
	for _, entry in ipairs(PageRows()) do
		if entry.kind == "header" and entry.text == heading then
			return entry
		end
	end
end
local function RowText(text)
	for _, entry in ipairs(PageRows()) do
		if entry.text == text then
			return entry
		end
	end
end

-- a recipe's cell clicked: its page; shift-click links it instead
Browser:Open("professions", alchemy.id, nil, nil, chosen)
Mock.RunTimers()
local chosenCell
for _, entry in ipairs(PageRows()) do
	chosenCell = chosenCell or (entry.recipe == chosen and entry)
end
Check(chosenCell and chosenCell.sub2:find(L["Recipe: %s"]:format(ns.ItemName(chosen.r)), 1, true)
	and chosenCell.sub2:find(Views.OriginKind(chosen.r), 1, true), "a recipe's cell: its recipe item and where it comes from")
local Handle = HandleModifiedItemClick
HandleModifiedItemClick = function()
	return true
end
Mock.Call(chosenCell.onClick, chosenCell, "LeftButton", fakeRow)
HandleModifiedItemClick = Handle
Check(Browser.recipes == nil, "a modified click links it: no page")
local listTitle = frame.page.title:GetText()
Mock.Call(chosenCell.onClick, chosenCell, "LeftButton", fakeRow)
Mock.RunTimers()
Check(Browser.recipes and Browser.recipes[1].recipe == chosen and frame.page.title:GetText() == Views.SpellName(chosen.s), "a click: the recipe's page")
Check(PageRows()[1].text == "« " .. L["Back: %s"]:format(listTitle), "back to the list: the first row")
Check(frame.page.info:GetText():find(L["Prices: vendors only (no Auctionator or MasterCrafter)"], 1, true), "no price addon: vendors' prices only")
local creates = Under(L["Creates"])
Check(creates[1] and creates[1].item == chosen.i and creates[1].second == nil and not creates[1].cell, "what it makes, across the page")
Check(not chosen.st or RowText(L["Raises: %s"]:format(Views.StatsText(chosen))), "what it raises")

-- the reagents: each with its count and price, or none known; their sum
local reagents = Under(L["Reagents"])
local function Sum(price)
	local total, none = 0, 0
	for i = 1, #chosen.re, 2 do
		local p = price(chosen.re[i])
		if p then
			total = total + p * chosen.re[i + 1]
		else
			none = none + 1
		end
	end
	return total, none
end
local sum, unpriced = Sum(function(id)
	return ns.VendorPrices[id]
end)
Check(#reagents >= #chosen.re / 2 and reagents[1].item == chosen.re[1], "a row for each reagent")
for i = 1, #chosen.re, 2 do
	local row = reagents[(i + 1) / 2]
	local price = ns.VendorPrices[chosen.re[i]]
	if price then
		Check(row.right == Views.MoneyText(price * chosen.re[i + 1]) and row.sub:find(L["vendor"], 1, true), "a reagent a vendor sells: its price")
	else
		Check(row.right == "—" and row.sub == L["%d × no price known"]:format(chosen.re[i + 1]), "a reagent with no price")
	end
end
Check(unpriced > 0 and HeaderOf(L["Reagents"]).right == Views.MoneyText(sum) .. " +?", "the sum, some reagents not counted")
Check(RowText(L["The reagents with a price"]).right == Views.MoneyText(sum), "the sum's row")
local noteFound = false
for _, entry in ipairs(PageRows()) do
	noteFound = noteFound or (entry.kind == "text" and entry.text:find(L["Prices come from Auctionator or MasterCrafter Forever: neither is on."], 1, true) ~= nil)
end
Check(noteFound, "no price for some: neither addon is on")

-- with Auctionator: the auction house's price, the vendor's where it's cheaper; what the item
-- fetches, and the profit
local auction = {}
for i = 1, #chosen.re, 2 do
	local id = chosen.re[i]
	auction[id] = ns.VendorPrices[id] and (ns.VendorPrices[id] + 500) or (1000 + i)
end
Auctionator = { API = { v1 = {
	GetAuctionPriceByItemID = function(caller, id)
		assert(caller == "dLootTable" and type(id) == "number")
		return auction[id]
	end,
	GetAuctionAgeByItemID = function(_, id)
		return auction[id] and 2 or nil
	end,
	GetVendorPriceByItemID = function()
		return nil
	end,
} } }
sum = Sum(function(id)
	return ns.VendorPrices[id] or auction[id]
end)
auction[chosen.i] = sum + 5000
Browser:Refresh()
reagents = Under(L["Reagents"])
for i = 1, #chosen.re, 2 do
	local row, id = reagents[(i + 1) / 2], chosen.re[i]
	if ns.VendorPrices[id] then
		Check(row.sub:find(L["vendor"], 1, true), "the vendor's price where it's cheaper")
	else
		Check(row.sub == L["%d × %s / %s"]:format(chosen.re[i + 1], Views.MoneyText(auction[id]), L["%s, %d d. ago"]:format("Auctionator", 2)),
			"Auctionator's price, and how old")
	end
end
Check(HeaderOf(L["Reagents"]).right == Views.MoneyText(sum) and RowText(L["The reagents in all"]).right == Views.MoneyText(sum), "every reagent priced: their sum")
Check(RowText(L["What it fetches (%s)"]:format("Auctionator")).right == Views.MoneyText(sum + 5000), "what the item fetches")
local profit = RowText(L["Profit"])
Check(profit and profit.right == Views.MoneyText(5000) and profit.rightColor[2] > profit.rightColor[1], "the profit, in green")
auction[chosen.i] = 1
Browser:Refresh()
Check(RowText(L["Loss"]) and RowText(L["Loss"]).right == Views.MoneyText(sum - 1), "a loss, when it fetches less")
Check(creates[1].item == chosen.i and Under(L["Creates"])[1].right == Views.MoneyText(1), "the item's price beside it")
Check(frame.page.info:GetText():find(L["Prices: %s"]:format("Auctionator"), 1, true), "the prices' addon named")

-- MasterCrafter Forever (no Auctionator): the average of its samples of the last two weeks, or
-- its last one; an addon's error doesn't come out
Auctionator = nil
local mcReagent = chosen.re[1]
for i = 1, #chosen.re, 2 do
	if not ns.VendorPrices[chosen.re[i]] then
		mcReagent = chosen.re[i]
	end
end
local DAY = 86400
MasterCrafterForeverDB = { prices = {
	[mcReagent] = { h = { { t = Mock.now - 20 * DAY, a = 99999 }, { t = Mock.now - DAY, a = 100 }, { t = Mock.now - 3600, a = 300 } } },
}, vendor = {} }
Browser:Refresh()
local mcRow
for _, row in ipairs(Under(L["Reagents"])) do
	mcRow = mcRow or (row.item == mcReagent and row)
end
Check(mcRow and mcRow.sub:find(Views.MoneyText(200), 1, true) and mcRow.sub:find(L["%s, today"]:format("MasterCrafter"), 1, true),
	"MasterCrafter: the average of its recent samples")
MasterCrafterForeverDB.prices[mcReagent].h = { { t = Mock.now - 30 * DAY, a = 777 } }
Check(ns.Prices.Auction(mcReagent) == 777 and select(3, ns.Prices.Auction(mcReagent)) == 30, "only old samples: the last one, and its age")
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function()
	error("Auctionator broke")
end } } }
local errors = #Mock.errors
Check(ns.Prices.Auction(mcReagent) == 777 and select(2, ns.Prices.Auction(mcReagent)) == "MasterCrafter", "Auctionator failing: MasterCrafter's price")
Browser:Refresh()
Check(#Mock.errors == errors, "another addon's error stays out")
Check(#ns.Prices.All(mcReagent) == 1 and ns.Prices.All(mcReagent)[1][1] == "MasterCrafter", "every price for the tooltip")
MasterCrafterForeverDB = { prices = {}, vendor = { [mcReagent] = 55 } }
Check(ns.Prices.Vendor(mcReagent) == 55 and select(2, ns.Prices.Vendor(mcReagent)) == "MasterCrafter", "a vendor's price MasterCrafter saw")
Auctionator, MasterCrafterForeverDB = nil, nil

-- where the recipe comes from: its item, then a row for each source; a click puts a waypoint there
local learning = Under(L["How it's learnt"])
local chosenSources = ns.RecipeSources[chosen.r]
Check(learning[1].item == chosen.r and #learning == 1 + #chosenSources + (chosen.t and 1 or 0), "the recipe item, then its sources")
local waypoints = {}
TomTom = { AddWaypoint = function(_, uiMap, x, y, options)
	waypoints[#waypoints + 1] = { uiMap, x, y, options.title }
end }
for i, source in ipairs(chosenSources) do
	local row = learning[i + 1]
	local ref = Views.OriginRef(source)
	local name, uiMap, x, y = ns.Place(ref or "n0")
	Check(row.icon ~= nil and row.text ~= nil, "a source's row")
	if ref and uiMap then
		Mock.Call(row.onClick, row, "LeftButton", fakeRow)
		local w = waypoints[#waypoints]
		Check(w and w[1] == uiMap and w[2] == x and w[3] == y and w[4] == name, "a source clicked: a waypoint at it")
		Check(row.sub == ns.PlaceText(ref) or row.sub == L["From %s"]:format(ns.PlaceText(ref)), "where it is under it")
	end
end
Check(#waypoints > 0, "waypoints set")
TomTom = nil
Poke(frame.page.list, { "RightButton" })

-- the other ways a recipe is learnt: a trainer, the skill itself, nothing known
local function First(test)
	for _, prof in ipairs(ns.Professions) do
		for _, recipe in ipairs(prof.recipes) do
			if test(recipe) then
				return recipe, prof
			end
		end
	end
end
local trained, trainedProf = First(function(r)
	return r.t and not r.r
end)
Browser:ShowRecipe(trained, trainedProf)
Check(Browser.recipes[#Browser.recipes].recipe == trained and RowText(L["A trainer teaches it"]), "a trainer's recipe")
local auto, autoProf = First(function(r)
	return r.a
end)
Browser:ShowRecipe(auto, autoProf)
Check(RowText(L["Learnt with the skill"]), "one learnt with the skill")
local lost, lostProf = First(function(r)
	return r.r and not ns.RecipeSources[r.r] and not r.t
end)
Browser:ShowRecipe(lost, lostProf)
local said = false
for _, entry in ipairs(PageRows()) do
	said = said or entry.text == L["Where this recipe comes from isn't known: no vendor, quest or loot in WoW Forever's data (EG Link, AllTheThings) has it."]
end
Check(said, "a recipe item from nowhere known: said so")
local enchantment, enchantmentProf = First(function(r)
	return not r.i and r.e
end)
Browser:ShowRecipe(enchantment, enchantmentProf)
Check(Under(L["Creates"])[1].spell == enchantment.s, "an enchantment's page: the enchantment")
Poke(frame.page.list, { "RightButton" })
do
	local piece, pieceProf = First(function(r)
		return r.set ~= nil and r.sm ~= nil
	end)
	Browser:ShowRecipe(piece, pieceProf)
	Check(RowText(L["A piece of: %s"]:format(Views.SetName(piece.set))) and RowText(L["Raises: %s"]:format(Views.StatsText(piece))),
		"a piece of a set: its set, and all it raises")
	Check(Views.StatsText(piece):find(Views.StatLabel(piece.st[#piece.st]), 1, true) ~= nil, "all it raises: what it isn't made for too")
end

-- a crafted reagent clicked: its recipe's page over this one; Back, Back: the list at the recipe
local crafty, craftyProf, reagent
for _, prof in ipairs(ns.Professions) do
	for _, recipe in ipairs(prof.recipes) do
		for i = 1, #(recipe.re or {}), 2 do
			if not crafty and Views.MadeBy(recipe.re[i]) then
				crafty, craftyProf, reagent = recipe, prof, recipe.re[i]
			end
		end
	end
end
Browser:Open("professions", craftyProf.id, nil, nil, crafty)
Mock.RunTimers()
local craftyList = frame.page.title:GetText()
Browser:ShowRecipe(crafty, craftyProf)
local reagentRow
for _, row in ipairs(Under(L["Reagents"])) do
	reagentRow = reagentRow or (row.item == reagent and row)
end
Check(reagentRow and reagentRow.made and reagentRow.tag == L["crafted"], "a reagent a profession makes: marked")
Mock.Call(reagentRow.onEnter, reagentRow, fakeRow)
GameTooltip:Hide()
Mock.Call(reagentRow.onClick, reagentRow, "LeftButton", fakeRow)
local inner = Views.MadeBy(reagent)[1].recipe
Check(#Browser.recipes == 2 and Browser.recipes[2].recipe == inner and frame.page.title:GetText() == Views.SpellName(inner.s), "clicked: its recipe's page")
Check(PageRows()[1].text == "« " .. L["Back: %s"]:format(Views.SpellName(crafty.s)), "back: to the recipe it's for")
Mock.Call(PageRows()[1].onClick, PageRows()[1], "LeftButton", fakeRow)
Check(#Browser.recipes == 1 and frame.page.title:GetText() == Views.SpellName(crafty.s), "Back: the first recipe")
Mock.Call(PageRows()[1].onClick, PageRows()[1], "LeftButton", fakeRow)
Mock.RunTimers()
Check(Browser.recipes == nil and frame.page.title:GetText() == craftyList, "Back again: the list")
local atRecipe
for _, entry in ipairs(PageRows()) do
	atRecipe = atRecipe or (entry.recipe == crafty and entry)
end
Check(atRecipe and frame.page.list.scroll:GetVerticalScroll() == math.min(atRecipe._y, frame.page.list:Range()), "the list at the recipe")

-- another page, another tab: the recipes' pages gone
Browser:ShowRecipe(crafty, craftyProf)
Click(Row(craftyProf.id))
Check(Browser.recipes ~= nil, "the entry folded: the recipe's page stays")
Browser:Open("professions", ProfessionOf(197).id .. ":" .. Views.ProfessionSections(ProfessionOf(197)).list[1].key)
Check(Browser.recipes == nil, "another sub-section: the recipe's page closed")
Browser:ShowRecipe(crafty, craftyProf)
Browser:SelectTab("factions")
Browser:SelectTab("professions")
Check(Browser.recipes == nil, "another tab: closed")

-- the quests' chains: each once, its steps in order with their numbers; the next step, what's behind the
-- player; folded, the list's own quests and the steps between them
;(function()
	local QuestLog = C_QuestLog
	local Done, Index = QuestLog.IsQuestFlaggedCompleted, QuestLog.GetLogIndexForQuestID
	local done, active = {}, {}
	QuestLog.IsQuestFlaggedCompleted = function(id)
		return done[id] or false
	end
	QuestLog.GetLogIndexForQuestID = function(id)
		return active[id] and 1 or nil
	end
	local inOrder, once, numbered, all = true, true, true, true
	local many = 0
	for _, inst in ipairs(ns.Instances) do
		local mine, shown = {}, {}
		for _, id in ipairs(inst.quests or {}) do
			if ns.QuestForMe(id) then
				mine[#mine + 1] = id
			end
		end
		for _, chain in ipairs(Views.Chains(mine)) do
			local step = {}
			many = many + (#chain.rows > 1 and 1 or 0)
			for i, row in ipairs(chain.rows) do
				inOrder = inOrder and (i == 1 or row.step - chain.rows[i - 1].step <= 1 and row.step >= chain.rows[i - 1].step)
				for _, id in ipairs(row.ids) do
					once = once and not shown[id]
					shown[id], step[id] = true, row.step
				end
			end
			for id, at in pairs(step) do
				for _, pre in ipairs(ns.Quests[id].p or {}) do
					numbered = numbered and (not step[pre] or step[pre] < at)
				end
			end
		end
		for _, id in ipairs(mine) do
			all = all and shown[id]
		end
	end
	Check(many > 20 and inOrder and once and numbered and all, "every dungeon's chains: each quest once, after those it needs")

	-- Egg Freezing: led to by Tinkee Steamboil (its own chain before it), Egg Collection after it
	local function Chain()
		local chain = Views.Chains({ 4734, 4735 })
		Check(#chain == 1, "two quests of one chain: one chain")
		local rows = {}
		for _, row in ipairs(chain[1].rows) do
			for _, id in ipairs(row.ids) do
				rows[id] = row
			end
		end
		return chain[1], rows
	end
	local chain, rows = Chain()
	Check(rows[4734].own and rows[4735].own and not rows[4907].own and rows[4907].note == "lead" and rows[4734].note == nil, "its own quests, the lead-in")
	Check(rows[4734].step == rows[4907].step + 1 and rows[4735].step == rows[4734].step + 1, "its steps")
	Check(chain.done == 0 and chain.next and chain.next.step == 1, "nothing done: the first step next")
	done[4734] = true
	chain, rows = Chain()
	Check(rows[4907].passed and rows[4907].state ~= "done" and chain.next == rows[4735] and chain.done == rows[4734].step, "the lead-in left out: behind the player")
	active[4735] = true
	chain, rows = Chain()
	Check(chain.next == rows[4735] and rows[4735].state == "active", "the quest in the log: the step to do")

	-- the rows: folded its own quests and the steps left out, unfolded all of them
	local open, redrawn = {}, 0
	local function Entries(filter)
		return Views.QuestEntries({ 4734, 4735 }, open, filter or "", function()
			redrawn = redrawn + 1
		end)
	end
	local entries, count = Entries()
	Check(count == 2 and entries[1].kind == "header" and entries[1].folded and entries[1].right == chain.done .. "/" .. #chain.rows, "the header: how many are done")
	Check(entries[1].sub == L["Next step: %s"]:format(ns.QuestTitle(4735)), "the header: the next step")
	Check(entries[2].gap and entries[2].railTop and entries[2].text == L["Steps %d–%d"]:format(1, rows[4907].step), "the steps before, as one row")
	Check(entries[3].quest == 4734 and entries[3].stepState == "done" and entries[4].quest == 4735 and entries[4].selected and entries[4].right == L["Next step"], "its own quests, the next one lit")
	Check(entries[5].gap and entries[5].railEnd, "the steps after")
	entries[2].onClick(entries[2], "LeftButton")
	entries = Entries()
	Check(redrawn == 1 and not entries[1].folded and #entries == #chain.rows + 2, "a click: every step")
	for i, row in ipairs(chain.rows) do
		Check(entries[i + 1].quest == row.id and entries[i + 1].step == tostring(row.step) and Views.IsQuestRow(entries[i + 1], row.ids[1]), "a step's number")
	end
	entries[1].onClick(entries[1], "LeftButton")
	Check(next(open) == nil and Entries()[1].folded, "another click: folded")
	open[4907] = true
	Check(not Entries()[1].folded, "opened at one of its quests: unfolded")
	Check(#Entries("zzzz") == 0, "none matches the search: nothing")

	-- Pip Quickwit's rewards: three quests of one step
	chain = Views.Chains({ 5047, 5063, 5067, 5068 })[1]
	Check(chain.steps == 2 and #chain.rows == 4 and chain.rows[2].step == 2 and chain.rows[4].step == 2 and not chain.rows[4].after, "quests side by side: one step")
	entries = Views.QuestEntries({ 5047, 5063, 5067, 5068 }, {}, "", function()
		redrawn = redrawn + 1
	end)
	entries[1].onClick(entries[1], "LeftButton")
	Check(entries[1].folded == nil and #entries == 6 and redrawn == 2, "a chain of the list's quests alone: all of it, nothing to fold")
	-- (a row's number and line drawn, and gone from a row that's no step)
	open = {}
	local list = ns.Widgets.List(UIParent)
	list.scroll:SetSize(400, 400)
	list:SetEntries((Entries()))
	Check(list.rows[3].step:GetText() == tostring(rows[4734].step), "the number on the row")
	Check(list.rows[3].rail:IsShown() and not list.rows[1].rail:IsShown() and not list.rows[2].stepEdge:IsShown(), "the line through the steps, no box where steps are left out")
	list.scroll:Hide()
	QuestLog.IsQuestFlaggedCompleted, QuestLog.GetLogIndexForQuestID = Done, Index
end)()

-- a quest's buttons: where it starts and ends under its row, and the way to it: Polestar's guide and arrow
-- where the player has it, else a waypoint
;(function()
	local QuestLog = C_QuestLog
	local Done, Index = QuestLog.IsQuestFlaggedCompleted, QuestLog.GetLogIndexForQuestID
	local TomTomBefore, PolestarBefore = TomTom, Polestar
	local active = {}
	QuestLog.IsQuestFlaggedCompleted = function()
		return false
	end
	QuestLog.GetLogIndexForQuestID = function(id)
		return active[id] and 1 or nil
	end
	-- (a quest given and taken by two creatures with a place, and one an item starts)
	local id, byItem
	for q, quest in pairs(ns.Quests) do
		if quest.s and quest.e and ns.QuestForMe(q) and #Views.Chains({ q })[1].rows == 1 then
			local _, map, x = ns.Place(quest.s[1])
			local _, map2, x2 = ns.Place(quest.e[1])
			if map and x and map2 and x2 and quest.s[1] ~= quest.e[1] and (not id or q < id) then
				id = q
			elseif quest.s[1]:sub(1, 1) == "i" and (not byItem or q < byItem) then
				byItem = q
			end
		end
	end
	Check(id and byItem, "quests to try the buttons on")
	local open, redrawn = {}, 0
	local function Entries(q)
		return (Views.QuestEntries({ q }, open, "", function()
			redrawn = redrawn + 1
		end))
	end
	local way, led = nil, nil
	TomTom = { AddWaypoint = function(_, uiMap, x, y, options)
		way = { uiMap, x, y, options.title }
	end }
	Polestar = nil
	local function At(ref)
		local _, map, x, y = ns.Place(ref)
		return way and way[1] == map and way[2] == x and way[3] == y
	end
	local quest = ns.Quests[id]
	local entry = Entries(id)[1]
	Check(#entry.buttons == 2 and entry.buttons[1].way == id and entry.buttons[2].where == id and not entry.buttons[2].lit, "a quest's two buttons")
	entry.buttons[2].onClick(entry)
	local entries = Entries(id)
	Check(redrawn == 1 and entries[1].buttons[2].lit and #entries == 1 + #quest.s + #quest.e, "where it starts and ends, under it")
	Check(entries[2].text == L["Starts: %s"]:format(ns.PlaceText(quest.s[1])) and entries[2].text:find("%(%d+, %d+%)"), "who gives it, with the coordinates")
	entries[2 + #quest.s].onClick()
	Check(At(quest.e[1]), "a click on a place: a waypoint to it")
	entries[1].buttons[2].onClick(entries[1])
	Check(#Entries(id) == 1 and next(open) == nil, "again: folded")
	open["where" .. byItem] = true
	local text = Entries(byItem)[2].text
	Check(text == L["Starts: %s"]:format(ns.PlaceText(ns.Quests[byItem].s[1])), "an item that starts it")
	open = {}

	-- no Polestar: a waypoint, to who takes it once it's in the log
	entry.buttons[1].onClick(entry)
	Check(At(quest.s[1]), "the way without Polestar: a waypoint to who gives it")
	active[id] = true
	entry.buttons[1].onClick(entry)
	Check(At(quest.e[1]), "in the log: to who takes it")
	active[id] = nil

	-- Polestar: its guide; no room for it, or none to be made: its arrow; hidden: a waypoint
	local asked, answer, hidden, lookup, shown = nil, { "lookup/quest/" .. id }, false, true, nil
	Polestar = {
		Hidden = function() return hidden end,
		LiteMode = function() return false end,
		Get = function(path) return path == "lookup.enabled" and lookup end,
		Set = function(path, value) shown = path == "ui.shown" and value end,
		Lookup = { Guide = function(kind, q)
			asked = kind .. q
			if answer == "error" then
				error("Polestar changed")
			end
			return answer[1], answer[2]
		end },
		Nav = { API = { version = 1, Navigate = function(owner, map, x, y, title)
			led = { owner, map, x, y, title }
			return true
		end } },
	}
	way = nil
	entry = Entries(id)[1]
	Check(entry.buttons[1].icon:find("Polestar", 1, true) and not entry.buttons[1].atlas, "Polestar's own icon")
	entry.buttons[1].onClick(entry)
	Check(asked == "quest" .. id and shown == true and not led and not way, "the way: Polestar's guide, and nothing over it")
	for _, no in ipairs({ { nil, "tabs" }, { nil, "unknown" }, "error" }) do
		answer, led = no, nil
		entry.buttons[1].onClick(entry)
		local _, map, x, y = ns.Place(quest.s[1])
		Check(led and led[1] == "dLootTable" and led[2] == map and led[3] == x and led[4] == y and not way, "no guide: Polestar's arrow")
	end
	lookup, led, asked = false, nil, nil
	entry.buttons[1].onClick(entry)
	Check(led and not asked, "its Lookup off: its arrow alone")
	hidden, led = true, nil
	entry.buttons[1].onClick(entry)
	Check(not led and At(quest.s[1]), "Polestar hidden: a waypoint")
	Check(not Entries(id)[1].buttons[1].icon:find("Polestar", 1, true), "and the pin's icon")

	-- a chain: the header's button leads to its next step; the places inside the line of steps
	Polestar = nil
	local rows = Views.QuestEntries({ 4734, 4735 }, { [4734] = true, where4734 = true }, "", function() end)
	local chain = Views.Chains({ 4734, 4735 })[1]
	Check(rows[1].buttons[1].way == chain.next.id, "the header's way: the next step")
	local list = ns.Widgets.List(UIParent)
	list.scroll:SetSize(400, 900)
	list:SetEntries(rows)
	local places = 0
	for _, row in ipairs(list.rows) do
		if row.entry.whereOf then
			places = places + 1
			Check(row.rail:IsShown() and not row.step:IsShown() and not (row.buttons[1] and row.buttons[1]:IsShown()), "a place's row: the line, no number, no buttons")
		elseif row.entry.quest then
			Check(row.buttons[1]:IsShown() and row.buttons[2]:IsShown(), "a step's buttons")
			for _, button in ipairs(row.buttons) do
				Mock.Call(button:GetScript("OnEnter"), button)
				Mock.Call(button:GetScript("OnLeave"), button)
			end
		end
	end
	Check(places >= 2, "the places of a step shown")
	list.scroll:Hide()
	TomTom, Polestar = TomTomBefore, PolestarBefore
	QuestLog.IsQuestFlaggedCompleted, QuestLog.GetLogIndexForQuestID = Done, Index
end)()

-- holidays: the one on now (the game's calendar) first and green; a holiday's quests and items
-- each a tab of its own
;(function()
	local function EventOf(id)
		for _, event in ipairs(ns.Events) do
			if event.id == id then
				return event
			end
		end
	end
	local darkmoon, harvest = EventOf(1), EventOf(17)
	Check(darkmoon and #darkmoon.quests > 0 and #darkmoon.items > 0 and harvest and #harvest.items == 0, "the Darkmoon Faire and the Harvest Festival")
	local nav = frame.navList
	local page = frame.page
	Mock.holidays = nil
	Browser:SelectTab("events")
	Mock.RunTimers()
	for _, entry in ipairs(nav.entries) do
		Check(not entry.active and entry.textColor == nil, "nothing on today: none marked")
	end
	Check((Mock.calendarOpened or 0) == 1, "the calendar asked for its events once")
	-- the Faire on today (the calendar turned two months on: today's still found)
	Mock.holidays = { "Some other day's thing", ns.EventName(darkmoon) }
	Mock.calendarShift = 2
	ns.db.selected.events = nil
	Browser:SelectTab("events")
	Mock.RunTimers()
	local onTop = nav.entries[1]
	Check(onTop.key == darkmoon.id and onTop.active and onTop.textColor == onTop.rightColor and onTop.right == ns.L["on now"], "the Faire on now: first, green")
	for i = 2, #nav.entries do
		Check(not nav.entries[i].active and (i == 2 or nav.entries[i - 1].text <= nav.entries[i].text), "the rest as they were, by name")
	end
	Check(Browser.key == darkmoon.id, "none chosen yet: the one on now opens")
	Check((page.info:GetText() or ""):find(ns.L["On now"], 1, true) ~= nil, "its page says it's on now")
	Check((Mock.calendarOpened or 0) == 1, "the calendar still asked only once")
	-- its quests onTop: a tab, the list under it
	local points = rawget(page.list.scroll, "__points")
	Check(page.tabs[1]:IsShown() and page.tabs[2]:IsShown() and points[#points][3] == -72, "the page's tabs over its list")
	local quests, items = 0, 0
	for _, entry in ipairs(page.list.entries) do
		quests = quests + (entry.quest and 1 or 0)
		items = items + (entry.item and 1 or 0)
	end
	Check(quests > 0 and items == 0, "the quests' tab: its quests, no items")
	Check(page.tabs[1].Text:GetText() == ns.L["Quests (%d)"]:format(#darkmoon.quests), "the tab says how many")
	-- the items' tab
	Mock.Call(page.tabs[2]:GetScript("OnClick"), page.tabs[2], "LeftButton")
	Mock.RunTimers()
	quests, items = 0, 0
	for _, entry in ipairs(page.list.entries) do
		quests = quests + (entry.quest and 1 or 0)
		items = items + (entry.item and 1 or 0)
	end
	Check(quests == 0 and items > 0 and Browser.state.events.part == "items", "the items' tab: its items, no quests")
	-- each Darkmoon deck under a header of its own: the deck, the trinket its quest gives for it, its
	-- cards from the Ace to the Eight, each saying which deck it goes into; none of them again after
	local function DecksShown()
		local list, at, count = page.list.entries, {}, {}
		for i, entry in ipairs(list) do
			if entry.kind == "header" and entry.deck then
				at[entry.deck] = i
			end
			if entry.item then
				count[entry.item] = (count[entry.item] or 0) + 1
			end
		end
		for _, deck in ipairs(darkmoon.decks) do
			local h = at[deck.item]
			if not (h and list[h].right == tostring(2 + #deck.cards) and list[h + 1].item == deck.item
					and list[h + 2].item == deck.rewards[1] and count[deck.item] == 1 and count[deck.rewards[1]] == 1
					and (list[h + 1].sub2 or ""):find(ns.ItemName(deck.rewards[1]), 1, true)) then
				return false
			end
			for n, card in ipairs(deck.cards) do
				local cell = list[h + 2 + n]
				if not (cell and cell.item == card and count[card] == 1 and (cell.sub2 or ""):find(ns.ItemName(deck.item), 1, true)) then
					return false
				end
			end
		end
		return true
	end
	Check(#(darkmoon.decks or {}) == 4 and #darkmoon.decks[1].cards == 8 and ns.ItemNames[darkmoon.decks[1].cards[1]]:find("Ace", 1, true)
		and ns.ItemNames[darkmoon.decks[1].cards[8]]:find("Eight", 1, true), "the Faire's four decks, eight cards each from the Ace")
	Check(DecksShown(), "each deck under its own header: the deck, its trinket, its cards")
	local rest = false
	for _, entry in ipairs(page.list.entries) do
		rest = rest or (entry.kind == "header" and not entry.deck and entry.text == ns.L["Accessories"])
	end
	Check(rest, "the Faire's other items after the decks, in their groups")
	-- in the window's grouping (the decks as they are)
	ns.db.groupBy = "skill"
	Browser:ShowSelection()
	local grouped = false
	for _, entry in ipairs(page.list.entries) do
		grouped = grouped or (entry.kind == "header" and entry.group ~= nil)
	end
	Check(grouped, "the items in the window's grouping")
	Check(DecksShown(), "the decks under their headers in the window's grouping too")
	ns.db.groupBy = nil
	-- a holiday with no items: its quests, whatever was chosen last
	Browser:Select(harvest.id)
	Mock.RunTimers()
	quests = 0
	for _, entry in ipairs(page.list.entries) do
		quests = quests + (entry.quest and 1 or 0)
	end
	Check(quests > 0, "no items: its quests")
	Browser:Select(darkmoon.id)
	Mock.RunTimers()
	local first = page.list.entries[1]
	Check(first and first.deck and page.list.entries[2].item == first.deck, "back at the Faire: the items, chosen last")
	-- one with no quests: its items, though quests were chosen last
	local itemsOnly = { id = 9999, name = "Items Only", quests = {}, items = { darkmoon.items[1] } }
	table.insert(ns.Events, itemsOnly)
	Browser.state.events.part = "quests"
	Browser:Select(itemsOnly.id)
	Mock.RunTimers()
	local shown
	for _, entry in ipairs(page.list.entries) do
		shown = shown or entry.item
	end
	Check(shown == darkmoon.items[1], "no quests: its items")
	table.remove(ns.Events)
	-- other pages: no tabs, the list right under the title
	Browser:Search("spell")
	Mock.RunTimers()
	Check(not page.tabs[1]:IsShown(), "a search: no tabs")
	Browser:ClearSearch()
	Browser:SelectTab("factions")
	Mock.RunTimers()
	points = rawget(page.list.scroll, "__points")
	Check(not page.tabs[1]:IsShown() and points[#points][3] == -46, "another tab: no tabs, the list under the title")
	Mock.holidays, Mock.calendarShift = nil, nil
	Browser.state.events.part = nil
end)()

-- the windows' grouping: as is, by level, by skill, by the player's class; every window's lists
;(function()
	local CLOTH, DAGGER, RING, QUEST, RECIPE = 7 * 4000, 7 * 4000 + 1, 7 * 4000 + 3, 7 * 4000 + 2, 7 * 4000 + 4
	-- how gear sits with a class: a warrior at 40 wears plate, at 39 mail; cloth below its best
	Check(Views.ClassFit(DAGGER, 1, 40) == "for" and Views.ClassFit(RING, 1, 40) == "for", "a warrior's dagger and ring")
	Check(Views.ClassFit(CLOTH, 1, 40) == "wear", "cloth: a warrior can wear it")
	Check(Views.ClassFit(QUEST, 1, 40) == "other" and Views.ClassFit(RECIPE, 1, 40) == "other", "not gear")
	Mock.armour = { [1] = 4, [2] = 3, [3] = 2, [4] = 1, [5] = 0 }
	Check(Views.ClassFit(1, 1, 40) == "for" and Views.ClassFit(1, 1, 39) == "not", "plate: a warrior's from 40")
	Check(Views.ClassFit(2, 1, 39) == "for" and Views.ClassFit(2, 1, 40) == "wear", "mail: before 40 a warrior's best")
	Check(Views.ClassFit(2, 3, 39) == "not" and Views.ClassFit(2, 3, 40) == "for" and Views.ClassFit(3, 3, 40) == "wear", "a hunter's mail from 40")
	Check(Views.ClassFit(1, 5, 60) == "not" and Views.ClassFit(3, 5, 60) == "not" and Views.ClassFit(4, 5, 60) == "for", "a priest: cloth only")
	Check(Views.ClassFit(3, 4, 60) == "for" and Views.ClassFit(2, 4, 60) == "not", "a rogue: leather")
	Check(Views.ClassFit(DAGGER, 5, 60) == "for" and Views.ClassFit(DAGGER, 2, 60) == "not", "daggers: a priest's, not a paladin's")
	Mock.armour = { [1] = { 1, "INVTYPE_CLOAK" }, [2] = { 6, "INVTYPE_SHIELD" }, [3] = { 8, "INVTYPE_RELIC" } }
	Check(Views.ClassFit(1, 1, 60) == "for", "a cloak: anyone's, though it's cloth")
	Check(Views.ClassFit(2, 1, 60) == "for" and Views.ClassFit(2, 4, 60) == "not", "a shield: a warrior's, not a rogue's")
	Check(Views.ClassFit(3, 11, 60) == "for" and Views.ClassFit(3, 7, 60) == "not", "an idol: a druid's only")
	Mock.armour = nil
	-- what's only for some classes (the data's): theirs, not the others'
	local mageOnly
	for id, mask in pairs(ns.ItemClasses) do
		if mask == 128 then
			mageOnly = id
			break
		end
	end
	Check(mageOnly ~= nil, "an item only for mages in the data")
	Check(Views.ClassFit(mageOnly, 1, 60) == "not" and Views.ClassFit(mageOnly, 8, 60) ~= "not", "a mage's item: not a warrior's")

	-- an entry's group under each grouping
	local G = Views.GroupOf
	local key, place, label = G({ item = 16367 }, "level")
	Check(ns.ItemLevel[16367] == 55 and key == "level51" and place == 51 and label == ns.L["Levels %d–%d"]:format(51, 55), "level 55: levels 51–55")
	Mock.level = 53
	Check(select(3, G({ item = 16367 }, "level")):find("ReadyCheck", 1, true) ~= nil, "the player's own levels marked")
	Mock.level = nil
	-- (the game hasn't sent it: what level it needs isn't known either)
	Mock.itemsLoaded = false
	Check(G({ item = QUEST }, "level") == "any" and select(2, G({ item = QUEST }, "level")) == 1000, "no level needed: last")
	Mock.itemsLoaded = true
	Check(G({ recipe = { k = 230, i = CLOTH } }, "skill") == "skill225" and select(3, G({ recipe = { k = 230 } }, "skill")) == ns.L["Skill %d–%d"]:format(225, 249),
		"a recipe at 230: skill 225–249")
	Check(select(3, G({ recipe = { k = 1 } }, "skill")) == ns.L["Skill %d–%d"]:format(1, 24), "the first: from 1")
	Check(G({ item = DAGGER }, "skill") == "weapon15" and select(3, G({ item = DAGGER }, "skill")) == "Daggers", "a dagger: Daggers")
	Check(G({ item = CLOTH }, "skill") == "armor1" and G({ item = RING }, "skill") == "accessory", "cloth and a ring")
	Check(G({ item = 288206 }, "skill") == "prof171", "a recipe item: its profession")
	Check(G({ item = CLOTH }, "class") == "wear" and G({ item = DAGGER }, "class") == "for", "the class: the player's (a warrior)")
	Check(G({ recipe = { k = 1, i = DAGGER } }, "class") == "for" and G({ recipe = { k = 1 } }, "class") == "other", "a recipe: what it makes")

	-- a list regrouped: its title, vendors and their header first; each item once under its group
	local titleRow = { text = "title", height = 40 }
	local quarter, npc = { kind = "header", text = "Quartermasters" }, { text = "npc" }
	local function Cell(id)
		return { cell = true, item = id, text = tostring(id) }
	end
	local a, b, c, d, again = Cell(DAGGER), Cell(CLOTH), Cell(RING), Cell(QUEST), Cell(DAGGER)
	local list = { titleRow, quarter, npc, { kind = "header", text = "Friendly" }, a, b, c, { kind = "header", text = "Honored" }, again, d }
	Check(Views.Regroup(list, "default") == list, "as is: the list itself")
	local out = Views.Regroup(list, "class")
	local shape = {}
	for _, entry in ipairs(out) do
		shape[#shape + 1] = entry.kind == "header" and ("[" .. (entry.group or entry.text) .. " " .. (entry.right or "") .. "]") or entry.text
	end
	local want = ("title [Quartermasters ] npc [for 2] %d %d [wear 1] %d [other 1] %d"):format(DAGGER, RING, CLOTH, QUEST)
	Check(table.concat(shape, " ") == want, "regrouped by class: " .. table.concat(shape, " "))
	local small = Views.Regroup({ a, b }, "class", true)
	Check(#small == 4 and small[1].kind == "text" and small[1].group == "for" and small[3].group == "wear", "the narrow panels: the groups as small lines")
	Check(Views.Regroup({ titleRow, npc }, "level")[1] == titleRow, "no cells: as it was")

	-- the window's button: the next, right-click the one before, round again
	local button = frame.grouping
	Check(Views.Grouping() == "default" and button:GetText() == ns.L["Grouping: as is"], "as is to start with")
	Mock.Call(button:GetScript("OnClick"), button, "LeftButton")
	Check(ns.db.groupBy == "level" and button:GetText() == ns.L["Grouping: by level"], "a click: by level")
	Mock.Call(button:GetScript("OnClick"), button, "RightButton")
	Check(Views.Grouping() == "default", "right-click: back")
	Mock.Call(button:GetScript("OnClick"), button, "RightButton")
	Check(Views.Grouping() == "class", "from the first, back to the last")
	Mock.Call(button:GetScript("OnEnter"), button)
	GameTooltip:Hide()

	-- every window: a dungeon's loot, by class
	Browser:Open("dungeons", ns.InstanceKey(deadmines))
	Mock.RunTimers()
	local loot = frame.instance
	loot:SetTab("loot")
	local allRow = loot.bosses.entries[1]
	Mock.Call(allRow.onClick, allRow, "LeftButton", fakeRow)
	Mock.RunTimers()
	local headers, lootCells = 0, 0
	local group
	for _, entry in ipairs(loot.list.entries) do
		if entry.kind == "header" then
			headers = headers + 1
			group = entry.group
		elseif entry.cell then
			lootCells = lootCells + 1
			Check(group ~= nil and Views.ClassFit(entry.item) == group, "the dungeon's loot under its class group")
		end
	end
	Check(headers >= 2 and lootCells > 5, ("the dungeon's loot by class: %d groups, %d items"):format(headers, lootCells))
	-- the narrow panel: each boss's loot in the groups, small lines
	local panel = ns.InstanceView:Create(UIParent, true)
	panel:SetInstance(deadmines)
	for _, boss in ipairs(deadmines.bosses) do
		ns.db.collapsed[deadmines.map .. ":" .. boss.name] = false
	end
	local groupLines, items = 0, 0
	local last
	for _, entry in ipairs(panel:FoldedEntries()) do
		if entry.kind == "text" and entry.group then
			groupLines = groupLines + 1
		elseif entry.cell then
			items = items + 1
			Check(last and (last.kind == "text" and last.group or last.cell), "a boss's item under a group's line")
		end
		last = entry
	end
	Check(groupLines >= 2 and items > 5, ("the narrow panel: %d lines, %d items"):format(groupLines, items))
	-- a profession's page, by level: each recipe once
	ns.db.groupBy = "level"
	local bs = ProfessionOf(164)
	Browser:Open("professions", bs.id .. ":chest")
	Mock.RunTimers()
	local seen, levels = {}, 0
	for _, entry in ipairs(frame.page.list.entries) do
		if entry.kind == "header" then
			levels = levels + 1
			Check(entry.group == "any" or entry.group:match("^level%d+$"), "a level's header")
		elseif entry.recipe then
			Check(not seen[entry.recipe], "each recipe once")
			seen[entry.recipe] = true
		end
	end
	Check(levels >= 2, "Blacksmithing's chests by level: " .. levels)
	-- a faction's page, by skill: its quartermasters still under their header
	ns.db.groupBy = "skill"
	local vendorFaction
	for _, faction in ipairs(ns.Factions) do
		if #faction.vendors > 0 and #faction.items >= 8 then
			vendorFaction = faction
			break
		end
	end
	Browser:Open("factions", vendorFaction.id)
	Mock.RunTimers()
	local factionRows = frame.page.list.entries
	Check(factionRows[1].kind == "header" and factionRows[1].text == ns.L["Quartermasters"] and factionRows[2].kind ~= "header", "the quartermasters first, under their header")
	local skillHeaders = 0
	for _, entry in ipairs(factionRows) do
		skillHeaders = skillHeaders + ((entry.kind == "header" and entry.group) and 1 or 0)
	end
	Check(skillHeaders >= 1, "its items under the skill's groups")
	-- the slash command
	SlashCmdList.DLOOTTABLE("group level")
	Check(Views.Grouping() == "level", "/dlt group level")
	SlashCmdList.DLOOTTABLE("group")
	Check(Views.Grouping() == "skill", "/dlt group: the next")
	ns.db.groupBy = nil
	Mock.RunTimers()
end)()

-- armour of two kinds on a slot's page: each kind down its own column, leather in the first, mail in
-- the second (a run between headers: line by line, the other things under them); as they come when
-- the width doesn't hold them, with more kinds than columns, one kind, and on the Sets page
-- (a function of its own: the main chunk is near Lua 5.1's 200 locals)
;(function()
	local lw = ProfessionOf(165)
	local list = frame.page.list
	local page
	for _, section in ipairs(Views.ProfessionSections(lw).list) do
		if section.key ~= "sets" and #section.things >= 8 then
			page = section
			break
		end
	end
	Check(page ~= nil, "a page of Leatherworking's with 8 recipes")
	-- (its things: the first and every third after it mail, the rest leather, the fifth not armour)
	local function Kinds(pick)
		Mock.armour = {}
		for i, recipe in ipairs(page.things) do
			if recipe.i then
				Mock.armour[recipe.i] = pick(i)
			end
		end
	end
	Kinds(function(i)
		return i == 5 and 0 or i % 3 == 1 and 3 or 2
	end)
	ns.db.minQuality = 0
	list.scroll:SetWidth(800)
	Browser:Open("professions", lw.id .. ":" .. page.key)
	Mock.RunTimers()
	local function Cells()
		local n = 0
		for _, entry in ipairs(list.given) do
			n = n + (entry.cell and 1 or 0)
		end
		return n
	end
	-- each run between headers: its leather and mail cells, in the order given, and the rest
	local function Runs(entries)
		local runs, run = {}, nil
		for _, entry in ipairs(entries) do
			if entry.cell then
				if not run then
					run = { [2] = {}, [3] = {}, rest = {}, all = {} }
					runs[#runs + 1] = run
				end
				local kind = Mock.armour[entry.item]
				local into = (kind == 2 or kind == 3) and run[kind] or run.rest
				into[#into + 1] = entry
				run.all[#run.all + 1] = entry
			else
				run = nil
			end
		end
		return runs
	end
	Check(#list.entries == #list.given and Cells() >= 8, "nothing lost laying them out")
	local lastY, both, rested = -1, 0, 0
	for _, entry in ipairs(list.entries) do
		Check(entry._y >= lastY, "laid out top to bottom (the list finds the rows in sight by it)")
		lastY = entry._y
	end
	local given, laid = Runs(list.given), Runs(list.entries)
	Check(#given == #laid and #given > 0, "the same runs between the same headers")
	for r, run in ipairs(laid) do
		for kind = 2, 3 do
			Check(#run[kind] == #given[r][kind], "every cell of its kind in its run")
			for k, cell in ipairs(run[kind]) do
				Check(cell == given[r][kind][k], "a column in the order given")
				Check(cell.col == kind - 1 and cell.cols == 2, "its own column")
				Check(cell._x == (kind == 2 and 0 or 400) and cell._w > 350 and cell._w < 400, "leather left, mail right, half the width each")
				Check(k == 1 or cell._y > run[kind][k - 1]._y, "one under another")
				local other = run[5 - kind][k]
				if other then
					Check(other._y == cell._y and other._h == cell._h, "side by side with the other kind's of its line")
					both = both + 1
				end
			end
		end
		local bottom = -1
		for kind = 2, 3 do
			for _, cell in ipairs(run[kind]) do
				bottom = math.max(bottom, cell._y)
			end
		end
		for k, cell in ipairs(run.rest) do
			Check(cell.col == nil and cell._y > bottom, "the rest under the columns")
			Check(cell._x == ((k - 1) % 2 == 0 and 0 or 400), "two to a line")
			rested = rested + 1
		end
	end
	Check(both > 0 and rested >= 1, ("lines of both kinds (%d), and the one not armour under them (%d)"):format(both, rested))
	-- too narrow for two: as they came, one to a line (the window made narrower: the list again)
	local original = list.given
	list.scroll:SetWidth(400)
	Check(list.columns == 1, "one column")
	for i, entry in ipairs(list.entries) do
		Check(entry == original[i] and (not entry.cell or entry._x == 0) and entry._col == nil, "as they came")
	end
	list.scroll:SetWidth(800)
	Check(list.entries[1] == list.given[1] and list.columns == 3, "wide again")
	local split = false
	for _, entry in ipairs(list.entries) do
		split = split or (entry.cell and entry._x == 400)
	end
	Check(split, "and in columns again")
	-- four kinds, three columns at most: as they come, three to a line
	Kinds(function(i)
		return (i - 1) % 4 + 1
	end)
	Browser:ShowSelection(true)
	local flowing = 0
	for _, entry in ipairs(list.entries) do
		if entry.cell then
			flowing = flowing + 1
			Check(entry.cols == 4 and entry._col == nil, "four kinds: no columns of their own")
		end
	end
	Check(flowing > 0 and list.entries[1] == list.given[1], "as they come")
	-- one kind: nothing to put apart
	Kinds(function()
		return 2
	end)
	Browser:ShowSelection(true)
	for _, entry in ipairs(list.entries) do
		Check(entry.col == nil and entry._col == nil, "one kind: no columns")
	end
	-- the Sets page: each set's pieces as the set has them
	local sets = Views.ProfessionSections(lw).byKey.sets
	Check(sets ~= nil, "Leatherworking's sets")
	Mock.armour = {}
	for i, recipe in ipairs(sets.things) do
		Mock.armour[recipe.i] = i % 2 == 0 and 3 or 2
	end
	Browser:Open("professions", lw.id .. ":sets")
	Mock.RunTimers()
	for _, entry in ipairs(list.entries) do
		Check(entry.col == nil, "the Sets page: no columns")
	end
	Mock.armour = nil
	list.scroll:SetHeight(0)

	-- the layout itself, on a list of its own: three leather, a mail and three other things under a
	-- header, then a run of none of their own
	local lone = ns.Widgets.List(UIParent)
	lone.scroll:SetSize(800, 300)
	local function Cell(name, col)
		return { cell = true, text = name, col = col, cols = col and 2 or nil }
	end
	local l1, l2, l3, m1 = Cell("l1", 1), Cell("l2", 1), Cell("l3", 1), Cell("m1", 2)
	local o1, o2, o3 = Cell("o1"), Cell("o2"), Cell("o3")
	local h1, h2 = { kind = "header", text = "h1" }, { kind = "header", text = "h2" }
	local a1, a2, a3, a4 = Cell("a1"), Cell("a2"), Cell("a3"), Cell("a4")
	lone:SetEntries({ h1, l1, o1, m1, l2, o2, l3, o3, h2, a1, a2, a3, a4 })
	local laidOut = {}
	for _, entry in ipairs(lone.entries) do
		laidOut[#laidOut + 1] = entry.text
	end
	Check(table.concat(laidOut, " ") == "h1 l1 m1 l2 l3 o1 o2 o3 h2 a1 a2 a3 a4", "laid out line by line: " .. table.concat(laidOut, " "))
	local function At(cell, x, line)
		return cell._x == x and cell._y == 24 + (line - 1) * 22
	end
	Check(At(l1, 0, 1) and At(m1, 400, 1) and At(l2, 0, 2) and At(l3, 0, 3), "leather down the first column, mail the second")
	Check(At(o1, 0, 4) and At(o2, 400, 4) and At(o3, 0, 5), "the rest two to a line under them")
	Check(h2._y == 24 + 5 * 22 and a1._x == 0 and a2._x == 266 and a3._x == 533 and a4._x == 0 and a4._y == a1._y + 22,
		"a run of none of their own: three to a line, the width's")
	-- mail longer than leather: its place in the lines after leather has run out
	local m2, m3 = Cell("m2", 2), Cell("m3", 2)
	lone:SetEntries({ h1, l1, m1, m2, m3 })
	Check(At(l1, 0, 1) and At(m1, 400, 1) and At(m2, 400, 2) and At(m3, 400, 3), "a column on its own past the other's end")
end)()

-- item sets: a page for each class (the player's opens first) and for each kind of the sets anyone
-- wears; a set: its header (the slots the player has a piece for), its variants, its
-- pieces with where each comes from, a click opening that; the player's side's sets before the
-- other side's; the search finds a set and opens its page at it. The battlegrounds: both sides'
-- factions with their quartermasters, the player's side's first; what honor buys, by side.
;(function()
	local L = ns.L
	local Views = ns.Views
	local quality, grouping = ns.db.minQuality, ns.db.groupBy
	ns.db.minQuality, ns.db.groupBy = 0, "default"
	Check(#ns.Sets > 100, "item sets: " .. #ns.Sets)
	local kinds = { c = true, p = true, d = true, o = true }
	local byID = {}
	for _, set in ipairs(ns.Sets) do
		byID[set.id] = set
		Check(#set.items > 0 and kinds[set.kind] and #set.bonus % 2 == 0, "a set's pieces, kind and bonuses: " .. set.id)
		Check(set.side == nil or set.side == 1 or set.side == 2, "a set's side: " .. set.id)
		for _, id in ipairs(set.items) do
			Check(ns.ItemQuality[id] ~= nil and ns.ItemNames[id] ~= nil, "a set's piece in Items.lua: " .. id)
		end
	end
	-- dungeon set 2: its pieces' spec variants (the server's hotfix) in it, for druids, from quests
	local feral = byID[1667]
	Check(feral and #feral.items > 8 and feral.classes == 1024, "Feralheart Raiment: its variants, for druids")
	local quests = 0
	for _, id in ipairs(feral and feral.items or {}) do
		for _, source in ipairs(ns.SetSources[id] or {}) do
			if source[1] == "q" and ns.Quests[source[2]] then
				quests = quests + 1
			end
		end
	end
	Check(quests > 0, "dungeon set 2's pieces: from quests")
	-- a battleground's PvP sets: one for each side
	local sides = {}
	for _, set in ipairs(ns.Sets) do
		if set.kind == "p" and set.side then
			sides[set.side] = (sides[set.side] or 0) + 1
		end
	end
	Check((sides[1] or 0) > 10 and (sides[2] or 0) > 10, "PvP sets of both sides")

	-- the tab: the classes, the player's (the mock's warrior) open, then the other kinds (the tab
	-- as it first opens: no page of it kept)
	-- (the other side's sets too, as the settings can show them: last, marked)
	ns.db.otherFaction = true
	Browser:ClearSearch()
	ns.db.selected.sets = nil
	Browser:SelectTab("sets")
	Mock.RunTimers()
	Check(Browser.key == "class:1", "the player's class's sets first: " .. tostring(Browser.key))
	local nav = NavList()
	local keys = {}
	for _, entry in ipairs(nav.entries) do
		if entry.key then
			keys[#keys + 1] = entry.key
		end
	end
	Check(keys[1] == "class:1" and keys[#keys]:match("^kind:"), "the classes, then the sets anyone wears: " .. table.concat(keys, " "))
	-- a set's page: its header, variants, pieces with their sources; the Horde's after the Alliance's
	local entries = frame.page.list.entries
	Check(entries[1].kind == "header" and entries[1].right:match("^0/%d+$"), "a set's header: no piece of it yet")
	local headers, pieces, bonuses, hordeAt = 0, 0, 0, nil
	for i, entry in ipairs(entries) do
		if entry.kind == "header" then
			headers = headers + 1
			if entry.right:find(ns.SideName(2), 1, true) then
				hordeAt = hordeAt or i
			end
		elseif entry.kind == "text" then
			bonuses = bonuses + 1
			Check(entry.text:match("^%(%d+%) "), "a bonus: the pieces it needs first: " .. entry.text)
		elseif entry.item then
			pieces = pieces + 1
			Check(entry.sub2 ~= nil and entry.sub2 ~= "", "a piece: where it comes from")
		end
	end
	Check(headers > 5 and pieces > 30 and bonuses == 0, ("a warrior's sets: %d, %d pieces, %d bonuses"):format(headers, pieces, bonuses))
	Check(hordeAt ~= nil, "the Horde's sets marked")
	for i = hordeAt or 1, #entries do
		local entry = entries[i]
		Check(entry.kind ~= "header" or entry.right:find(ns.SideName(2), 1, true), "the other side's sets last")
	end
	Check(frame.page.info:GetText() == L["%d sets"]:format(headers), "how many sets: " .. frame.page.info:GetText())
	-- a piece the player has: checked, its slot counted
	local GetItemCount = C_Item.GetItemCount
	local owned
	for _, entry in ipairs(entries) do
		if entry.item and not owned then
			owned = entry.item
		end
	end
	C_Item.GetItemCount = function(id)
		return id == owned and 1 or 0
	end
	Browser:Refresh()
	entries = frame.page.list.entries
	local checked = false
	for _, entry in ipairs(entries) do
		if entry.item == owned then
			checked = entry.right ~= nil and entry.right:find("ReadyCheck", 1, true) ~= nil
		end
	end
	Check(checked and entries[1].right:match("^1/%d+$"), "a piece the player has: checked, counted")
	C_Item.GetItemCount = GetItemCount
	-- Specialisations are separate groups, with all eight slots of each variant.
	local _, _, variants = ns.Providers.sets.Content("class:11", "", { part = "T0.5" })
	local groups, seen, role = {}, {}, nil
	for _, entry in ipairs(variants) do
		if entry.spec then role = entry.spec end
		if entry.item then
			Check(role and not seen[entry.item], "one group per piece")
			seen[entry.item] = true
			groups[role] = (groups[role] or 0) + 1
		end
	end
	local n = 0
	for _, count in pairs(groups) do n = n + 1; Check(count == 8, "eight pieces per variant") end
	Check(n == 5, "four druid specs and base")
	local _, _, raid = ns.Providers.sets.Content("class:11", "", { part = "T1" })
	Check(raid[1].text:find("T1", 1, true), "tier one only")
	do
		local count, quests = 0, {}
		for _, class in ipairs({ 1, 2, 3, 4, 5, 7, 8, 9, 11 }) do
			local state = { part = "T1" }
			local key = "class:" .. class
			local _, _, pieces = ns.Providers.sets.Content(key, "", state)
			for _, cell in ipairs(pieces) do
				local ex = cell.exchange
				if ex then
					count = count + 1
					quests[ex.quest] = true
					for _, item in ipairs(ex.items) do
						local source = (Views.Sources(item) or {})[1]
						Check(source and source.kind == "boss", "T1 requirement has a dungeon or raid source: " .. item)
					end
					if cell.item == 280455 or cell.item == 280453 then
						cell.onPlainClick()
						local _, _, expanded = ns.Providers.sets.Content(key, "", state)
						local pos
						for j, row in ipairs(expanded) do if row.item == cell.item then pos = j end end
						Check(expanded[pos + 1].quest == (cell.item == 280455 and 98970 or 99033), "mage T1 quest")
						for j, id in ipairs(ex.items) do
							local row = expanded[pos + 1 + j]
							Check(row.item == id and row.onPlainClick and row.sub2, "clickable T1 requirement")
						end
						cell.onPlainClick()
						Check(not state.exchange, "collapse quest")
					end
				end
			end
		end
		local total = 0
		for _ in pairs(quests) do total = total + 1 end
		Check(count == 108 and total == 18, "six quest pieces per T1 set and three token groups")
	end
	Browser:Refresh()
	-- a piece clicked: its source opened (a boss, a recipe, a faction, honor)
	for _, entry in ipairs(frame.page.list.entries) do
		local list = entry.item and Views.Sources(entry.item)
		if list then
			local tab = ns.SourceTarget(list[1])
			Mock.Call(entry.onClick, entry, "LeftButton", fakeRow)
			Mock.RunTimers()
			Check(Browser.tab == tab, "a piece clicked: its source's tab, " .. tostring(tab))
			break
		end
	end
	-- a Horde player: the Horde's sets first
	local UnitFactionGroup0 = UnitFactionGroup
	UnitFactionGroup = function()
		return "Horde", "Horde"
	end
	Browser:Open("sets", "class:1")
	Mock.RunTimers()
	entries = frame.page.list.entries
	local allianceSeen = false
	for _, entry in ipairs(entries) do
		if entry.kind == "header" then
			if entry.right:find(ns.SideName(1), 1, true) then
				allianceSeen = true
			else
				Check(not allianceSeen, "a Horde player: the Alliance's sets last")
			end
		end
	end
	Check(allianceSeen, "the Alliance's sets marked for the Horde")
	ns.db.otherFaction = false
	Browser:Open("sets", "class:1")
	Mock.RunTimers()
	local alliancePieces = 0
	for _, entry in ipairs(frame.page.list.entries) do
		Check(not (entry.kind == "header" and entry.right:find(ns.SideName(1), 1, true)), "a Horde player: no Alliance set")
		alliancePieces = alliancePieces + (entry.item and ns.ItemSide(entry.item) == 1 and 1 or 0)
	end
	Check(alliancePieces == 0, "a Horde player: no Alliance piece")
	-- the battlegrounds: the player's side's faction first, both with their quartermasters
	Browser:Open("pvp", "bg:489")
	Mock.RunTimers()
	local warsong = frame.page.list.entries
	Check(warsong[1].kind == "header" and warsong[1].text == ns.FactionName(889, "Warsong Outriders"), "Warsong Gulch: the Horde's faction first")
	-- what honor buys: the Horde's under its name first
	Browser:Open("pvp", "honor")
	Mock.RunTimers()
	Check(frame.page.list.entries[1].kind == "header" and frame.page.list.entries[1].text == ns.SideName(2), "honor: the player's side first")
	local markRow, markShown = nil, false
	for _, row in ipairs(ns.PvP.honor) do
		markRow = markRow or (row[5] and row)
	end
	for _, entry in ipairs(frame.page.list.entries) do
		if entry.item == markRow[1] then
			markShown = entry.sub2:find(ns.ItemName(markRow[5]), 1, true) ~= nil
		end
	end
	Check(markShown, "honor: the marks it costs too under the item")
	UnitFactionGroup = UnitFactionGroup0
	Browser:Open("pvp", "bg:489")
	Mock.RunTimers()
	warsong = frame.page.list.entries
	local factions, vendors = {}, 0
	for _, entry in ipairs(warsong) do
		if entry.kind == "header" and (entry.text == ns.FactionName(890, "Silverwing Sentinels") or entry.text == ns.FactionName(889, "Warsong Outriders")) then
			factions[#factions + 1] = entry.text
		elseif entry.indent == 1 and not entry.cell then
			vendors = vendors + 1
		end
	end
	Check(#factions == 1 and factions[1] == ns.FactionName(890, "Silverwing Sentinels") and vendors >= 1,
		"Warsong Gulch: the player's side's faction, its quartermasters")
	-- the other side's PvP rewards and reputations: left out unless the settings show them
	local function Shown(key, id)
		Browser:Open("pvp", key)
		Mock.RunTimers()
		for _, entry in ipairs(frame.page.list.entries) do
			if entry.item == id then
				return true
			end
		end
		return false
	end
	local function InNav(id)
		for _, entry in ipairs(ns.Providers.factions.Nav("")) do
			if entry.key == id then
				return true
			end
		end
		return false
	end
	Check(ns.ItemSide(18854) == 1 and ns.ItemSide(18834) == 2 and ns.ItemSide(19578) == nil,
		"the sides of the Insignias of the Alliance and the Horde, both sides' Berserker Bracers")
	Check(Shown("ranks", 18854) and not Shown("ranks", 18834), "PvP ranks: the Alliance's Insignia for the Alliance, not the Horde's")
	Check(not ns.ItemForMe(18834) and ns.ItemForMe(19578) and ns.ItemForMe(2589), "an item of the other side, of both, of none")
	local horde
	for _, entry in ipairs(frame.page.list.entries) do
		horde = horde or entry.kind == "header" and entry.text == ns.SideName(2)
	end
	Browser:Open("pvp", "honor")
	Mock.RunTimers()
	for _, entry in ipairs(frame.page.list.entries) do
		Check(not (entry.kind == "header" and entry.text == ns.SideName(2)), "honor: no Horde section for the Alliance")
	end
	local ours, theirs
	for _, f in ipairs(ns.Factions) do
		ours = ours or f.side == 1 and f
		theirs = theirs or f.side == 2 and f
	end
	Check(ours and theirs and InNav(ours.id) and not InNav(theirs.id),
		"factions: the Alliance's for the Alliance, not the Horde's: " .. tostring(theirs and theirs.name))
	ns.db.otherFaction = true
	Check(Shown("ranks", 18834) and InNav(theirs.id) and ns.ItemForMe(18834), "the settings show the other side's too")
	Browser:Open("pvp", "bg:489")
	Mock.RunTimers()
	factions = {}
	for _, entry in ipairs(frame.page.list.entries) do
		if entry.kind == "header" and (entry.text == ns.FactionName(890, "Silverwing Sentinels") or entry.text == ns.FactionName(889, "Warsong Outriders")) then
			factions[#factions + 1] = entry.text
		end
	end
	Check(#factions == 2 and factions[1] == ns.FactionName(890, "Silverwing Sentinels"), "Warsong Gulch with the other side: both sides' factions")
	ns.db.otherFaction = false
	-- the Alterac Valley and Darkspear Islands factions: things to buy
	for _, id in ipairs({ 729, 730, 889, 890, 2798, 2799 }) do
		local faction
		for _, f in ipairs(ns.Factions) do
			if f.id == id then
				faction = f
			end
		end
		Check(faction and #faction.items >= 10 and #faction.vendors > 0, "a battleground's faction sells: " .. id)
	end
	-- honor: a price or "Bought with honor", the marks it costs too
	local marks = 0
	for _, row in ipairs(ns.PvP.honor) do
		local source
		for _, s in ipairs(Views.Sources(row[1])) do
			if s.kind == "honor" then
				source = s
			end
		end
		local text = Views.SourceText(source)
		Check(text ~= nil and text ~= "", "honor's source: " .. row[1])
		if row[5] and row[6] then
			marks = marks + 1
			Check(text:find(ns.ItemName(row[5]), 1, true) ~= nil, "the marks it costs too: " .. text)
		end
	end
	Check(marks > 0, "honor with marks: " .. marks)
	-- the search: a set by its name, its page opened at it
	local set = byID[1667]
	Browser:Search(Views.SetName(set.id))
	Mock.RunTimers()
	local result
	for _, entry in ipairs(frame.page.list.entries) do
		if entry.text == Views.SetName(set.id) and entry.onClick then
			result = entry
		end
	end
	Check(result ~= nil, "a set found by its name")
	if result then
		Mock.Call(result.onClick, result, "LeftButton", fakeRow)
		Mock.RunTimers()
		Check(Browser.tab == "sets" and Browser.key == "class:11", "a set found: its class's page")
	end
	Poke(frame.page.list)
	ns.db.minQuality, ns.db.groupBy = quality, grouping
	Browser:Refresh()
end)()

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
-- The dungeons list: by level, the wings of one dungeon together under its name (Scarlet
-- Monastery's four, Dire Maul's three, Blackrock Spire's and Stratholme's two), each by its own part
-- of the name, a long name in two lines where one doesn't hold it.
;(function()
	local nav = ns.Providers.dungeons.Nav("")
	local seen, last, headers = {}, nil, 0
	for i, e in ipairs(nav) do
		if e.inst then
			local map = e.inst.map
			Check(not seen[map] or last == map, "a dungeon's wings one after another")
			seen[map], last = true, map
			Check(e.wrap == true and e.wrapRoom, "a long name may take two lines")
		else
			headers = headers + 1
			Check(e.kind == "header" and nav[i + 1] and nav[i + 1].inst and nav[i + 1].inst.map == e.wing
				and nav[i + 1].indent == 1, "a dungeon's name over its wings, indented")
			last = e.wing
		end
	end
	Check(headers == 4, "four dungeons in wings")
	if locale == "enUS" then
		local texts = {}
		for _, e in ipairs(nav) do
			texts[e.text] = true
		end
		Check(texts["Scarlet Monastery"] and texts.Graveyard and texts.Cathedral and texts["Dire Maul"] and texts.East
			and texts["Blackrock Spire"] and texts.Lower and texts.Upper and texts["Main Gate"], "the wings by their own part of the name")
	end
	local own, wings = ns.WingNames(229, { "Нижняя часть пика Черной горы", "Верхняя часть пика Черной горы" })
	Check(wings[1] == "Нижняя часть" and wings[2] == "Верхняя часть" and own == "Пика Черной горы", "Russian wings: the common noun with the wing")
	own, wings = ns.WingNames(189, { "Монастырь Алого ордена: собор", "Монастырь Алого ордена: кладбище" })
	Check(own == "Монастырь Алого ордена" and wings[1] == "Собор" and wings[2] == "Кладбище", "Russian wings: a capital, the letters whole")
	-- the list's rows taller for two lines (the mock's text: 6 pixels a letter, 14 a line)
	local list = Widgets.List(frame.content)
	list.scroll:SetWidth(200)
	local long = { key = 1, text = "A very long dungeon name that takes two lines", wrap = true, wrapRoom = 56, height = 26 }
	local short = { key = 2, text = "Short", wrap = true, wrapRoom = 56, height = 26 }
	list:SetEntries({ short, long })
	Check(short._h == 26, "a short name: one line")
end)()

-- The bosses in the order they're killed (Data/BossOrder.lua, AtlasLoot Forever's), the shared loot
-- and trash after them
;(function()
	for _, inst in ipairs(ns.Instances) do
		local order = ns.BossOrder[inst.name]
		if order then
			local rank, last, extra = {}, 0, false
			for i, name in ipairs(order) do
				rank[name] = i
			end
			for _, boss in ipairs(inst.bosses) do
				if boss.shared or boss.trash or boss.rare then
					extra = true
				else
					Check(not extra, inst.name .. ": the shared loot, trash and rares after the bosses")
					if rank[boss.name] then
						Check(rank[boss.name] > last, inst.name .. ": " .. boss.name .. " in the order they're killed")
						last = rank[boss.name]
					end
				end
			end
		end
	end
	local deadmines
	for _, inst in ipairs(ns.Instances) do
		if inst.name == "Deadmines" then
			deadmines = inst
		end
	end
	-- (the raids': LibForeverLoot's own order, the way through the raid)
	for name, want in pairs({
		["Hyjal Summit"] = { 3337, 3344, 3338, 3345, 3346, 3339, 3340, 3341, 3342, 3343, 3347, 3348, 3349 },
		["The Barrow Deeps"] = { 3491, 3486, 3484, 3489, 3483, 3487, 3485, 3490, 3488 },
	}) do
		for _, inst in ipairs(ns.Instances) do
			if inst.name == name then
				for i, encounter in ipairs(want) do
					Check(inst.bosses[i].enc == encounter, name .. ": boss " .. i .. " is encounter " .. encounter .. ", not " .. tostring(inst.bosses[i].enc))
				end
			end
		end
	end
	local at = {}
	for i, boss in ipairs(deadmines.bosses) do
		at[boss.name] = i
	end
	Check(at["Rhahk'Zor"] < at.Sneed and at.Sneed < at["Captain Greenskin"] and at.Cookie < at["Edwin VanCleef"], "the Deadmines: the way in, Cookie before VanCleef")
end)()

-- Where the player is: the window opens at the dungeon they're in (its wing) at its nearest boss:
-- a boss in sight, else the first not killed on their floor, else the first not killed
;(function()
	local Locate = ns.Locate
	local saved = { IsInInstance, GetInstanceInfo, UnitGUID, C_Map.GetBestMapForUnit, C_Map.GetMapGroupID, C_Map.GetMapGroupMembersInfo }
	local map, lfg, units, here = 189, nil, {}, nil
	IsInInstance = function() return true, "party" end
	GetInstanceInfo = function() return "Scarlet Monastery", "party", 1, "Normal", 5, 0, false, map, 5, lfg end
	UnitGUID = function(unit) return units[unit] end
	C_Map.GetBestMapForUnit = function() return here end
	C_Map.GetMapGroupID = function() return 7 end
	C_Map.GetMapGroupMembersInfo = function()
		local floors = {}
		for i, floor in ipairs(ns.DungeonMaps[map]) do
			floors[i] = { mapID = 900 + i, name = floor.name .. "?", relativeHeightIndex = i }
		end
		return floors
	end
	local function Wing(name)
		for _, inst in ipairs(ns.Instances) do
			if inst.name == name then
				return inst
			end
		end
	end
	local function Boss(inst, name)
		for _, boss in ipairs(inst.bosses) do
			if boss.name == name then
				return boss
			end
		end
	end
	local armory, library = Wing("Scarlet Monastery - Armory"), Wing("Scarlet Monastery - Library")
	-- Herod targeted: the Armory, Herod
	units.target = ("Creature-0-1-189-1-%d-00001234AB"):format(Boss(armory, "Herod").npc[1])
	local tab, key, boss = Locate:Here()
	Check(tab == "dungeons" and key == ns.InstanceKey(armory) and boss.name == "Herod", "a boss targeted: its wing, that boss")
	-- nothing in sight, on the Library's floor: the Library's first boss, then the next once it's killed
	units.target = nil
	here = 900 + library.floors[1]
	tab, key, boss = Locate:Here()
	local first = Locate:NextBoss(library, library.floors[1])
	Check(key == ns.InstanceKey(library) and boss == first and boss == library.bosses[1], "on a wing's floor: its first boss")
	Mock.FireEvent("ENCOUNTER_END", first.enc, first.name, 1, 5, 1)
	tab, key, boss = Locate:Here()
	Check(boss ~= first and boss == library.bosses[2], "the first killed: the next one")
	-- the window opened there, with the setting on; not with it off
	Browser.frame:Hide()
	ns.Toggle()
	Check(Browser:IsShown() and Browser.key == ns.InstanceKey(library) and frame.instance:Chosen() == boss, "the window opens at the dungeon, at that boss")
	Browser.frame:Hide()
	ns.db.openHere = false
	Browser:Open("raids")
	Browser.frame:Hide()
	ns.Toggle()
	Check(Browser.tab == "raids", "the setting off: as it was")
	ns.db.openHere = nil
	-- Blackrock Spire: the group finder's dungeon tells the wing
	map, lfg, here = 229, 43, nil
	tab, key = Locate:Here()
	Check(key == ns.InstanceKey(Wing("Upper Blackrock Spire")), "the group finder's dungeon: Upper Blackrock Spire")
	-- another instance: the kills forgotten
	Mock.FireEvent("PLAYER_ENTERING_WORLD")
	Check(next(Locate.killed) == nil, "another instance: the kills forgotten")
	-- out of every instance: nothing
	IsInInstance = function() return false end
	Check(Locate:Here() == nil, "out of an instance: nowhere")
	IsInInstance, GetInstanceInfo, UnitGUID = saved[1], saved[2], saved[3]
	C_Map.GetBestMapForUnit, C_Map.GetMapGroupID, C_Map.GetMapGroupMembersInfo = saved[4], saved[5], saved[6]
	Browser.frame:Hide()
end)()

-- Standalone browser navigation and saved items.
do
	local B = ns.Browser
	local f, v = B.frame, B.frame.instance
	ns.db.minQuality = 0
	B:Open("dungeons", ns.Providers.dungeons.Nav("")[1].key)
	v:SetTab("loot")
	v:Choose(v.inst.bosses[1])
	local before = v:Chosen()
	B:StepBoss(v, 1)
	local after = v:Chosen()
	Check(before ~= after, "boss step")
	B:Travel(false)
	Check(v:Chosen() == before, "back to first boss")
	B:Travel(true)
	Check(v:Chosen() == after, "forward to second boss")
	v.sortButton:Click()
	local prev, id = 101
	for _, cell in ipairs(v.list.entries) do
		if cell.item then
			id = id or cell.item
			local n = math.abs(cell.chance or 0)
			Check(n <= prev, "chance descending")
			prev = n
		end
	end
	Check(id and ns.Views.ItemFound(id, tostring(id)), "lookup by ID")
	B:ToggleFavorite(id)
	f.saved:Click()
	Check(f.page.list.entries[1].item == id, "favorite saved")
	B:Overlay(id)
	Check(#f.page.list.entries > 0 and f.page.list.entries[1].item == id, "item sources")
	B:ToggleFavorite(id)
	Check(not ns.db.favorites[id], "favorite removed")
	B:Open("sets", "class:11")
	B:SetPageTab("T0.5")
	Check(f.page.list.entries[1].text:find("T0.5", 1, true), "tier selector")
end

-- The settings host loads on demand and shares registrations across copies.
InCombatLockdown = function() return false end
SlashCmdList.LIBFOREVERUI()
local ui = ns.DanpielUI
local hub = ui.frame
Check(hub.hosts.dLootTable.settings:IsVisible(), "loot settings mounted")
local other = {}
assert(loadfile("LibDanpielUI.lua"))("dExtra", other)
Check(other.DanpielUI == ui, "one embedded library")
other.DanpielUI:Register("dExtra", "test", function(host)
	ui:Rows(host, { { title = "test", run = function() ui:Menu("dLootTable") end } })
end)
local extra
for _, button in ipairs(hub.nav) do
	if button:IsShown() and button.label:GetText() == "test" then
		extra = button
	end
end
Check(extra ~= nil, "the new registration in the sidebar while open")
extra:Click()
Check(ui.active == "dExtra" and not hub.hosts.dLootTable:IsShown(), "new registration while open")
hub.hosts.dExtra.rows[1]:Click()
Check(ui.active == "dLootTable" and hub.hosts.dLootTable:IsVisible(), "return to loot settings")
hub:Hide()

-- the library's loot tables (both copies) as they loaded, after all of it: the player's own loot
-- windows went onto the addon's copies (ns.WritableLoot)
;(function()
	for i, copy in ipairs({ LootTest.firstCopy, LootTest.lib.instances }) do
		local before, same = LootTest.before[i], true
		for boss, loot in pairs(LootTest.Of(copy)) do
			same = same and before[boss] == loot
		end
		Check(same, "LibForeverLoot's loot tables unchanged (copy " .. i .. ")")
	end
end)()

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
