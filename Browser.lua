-- The browser: a window with a tab for each kind of list (dungeons, raids, professions, factions,
-- PvP, holidays), the tab's list on the left and what's chosen in it on the right, and a search
-- over everything. /dlt, the key binding or the addon compartment open it.

local _, ns = ...
local L = ns.L
local Skin = ns.Skin
local Widgets = ns.Widgets

local Browser = { state = {} }
ns.Browser = Browser

local TABS = { "dungeons", "raids", "professions", "factions", "pvp", "sets", "events" }
-- (wide enough for the loot grid's two columns beside the bosses; narrower, it's one)
local WIDTH, HEIGHT = 1000, 640
ns.BROWSER_WIDTH = WIDTH
local NAV_W = 220
local TOP = 90
local PAGE_TOP, PAGE_TABS_TOP = 46, 72   -- (the page's list under its title; under its tabs too)
local BOTTOM = 36

local QUALITIES = { 0, 2, 3, 4 }
local QUALITY_LABEL = { [0] = "all", [2] = "Uncommon+", [3] = "Rare+", [4] = "Epic+" }

------------------------------------------------------------------------
-- Building the window
------------------------------------------------------------------------

local function SavePlace(frame)
	local point, _, relative, x, y = frame:GetPoint(1)
	ns.db.window = { point = point, relative = relative, x = x, y = y, w = frame:GetWidth(), h = frame:GetHeight() }
end

local function RestorePlace(frame)
	local place = ns.db.window
	frame:ClearAllPoints()
	if place and place.point then
		frame:SetSize(place.w or WIDTH, place.h or HEIGHT)
		frame:SetPoint(place.point, UIParent, place.relative or place.point, place.x or 0, place.y or 0)
	else
		frame:SetSize(WIDTH, HEIGHT)
		frame:SetPoint("CENTER")
	end
end

local function QualityText()
	local min = ns.db.minQuality or 0
	if min == 0 then
		return L["Quality: all"]
	end
	local _, _, _, hex = ns.QualityColor(min)
	return L["Quality: %s"]:format((hex or "") .. L[QUALITY_LABEL[min]] .. "|r")
end

-- (the window's grouping, Views/Common.lua's: every window's lists)
local GROUPING_LABEL = {
	default = "Grouping: as is",
	level = "Grouping: by level",
	skill = "Grouping: by skill",
	class = "Grouping: by class",
}

local GROUPING_HELP = {
	default = "As is: each list's own groups (the kind of loot, what a recipe raises, the standing)",
	level = "By level: the level an item needs, five levels at a time",
	skill = "By skill: recipes by the skill they need, gear by weapon skill or kind of armour, recipe items by profession",
	class = "By class: what's for your class, what it can wear, what it can't use",
}

local function GroupingText()
	return L[GROUPING_LABEL[ns.Views.Grouping()]]
end

-- The next grouping (step 1) or the one before (-1); every window's lists in its groups.
function Browser:StepGrouping(step)
	local modes = ns.Views.GROUPINGS
	local now = ns.Views.Grouping()
	for i, mode in ipairs(modes) do
		if mode == now then
			ns.db.groupBy = modes[(i - 1 + step) % #modes + 1]
			break
		end
	end
	if self.frame then
		self.frame.grouping:SetText(GroupingText())
	end
	ns.Fire("Changed")
	if self.frame and self.frame:IsShown() and self.frame.page:IsShown() then
		self:ShowSelection()
	end
end

local function GroupingEnter(button)
	GameTooltip:SetOwner(button, "ANCHOR_TOP")
	GameTooltip:AddLine(L["Grouping"], 1, 0.82, 0)
	local now = ns.Views.Grouping()
	for _, mode in ipairs(ns.Views.GROUPINGS) do
		local on = mode == now
		local shade = on and 1 or 0.7
		GameTooltip:AddLine((on and "> " or "   ") .. L[GROUPING_HELP[mode]], shade, shade, shade, true)
	end
	GameTooltip:AddLine(L["Every window's lists. Click: the next / Right-click: the one before"], 0.5, 0.5, 0.5, true)
	GameTooltip:Show()
end

local function CreatePage(parent)
	local page = CreateFrame("Frame", nil, parent)
	page.title = page:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	page.title:SetPoint("TOPLEFT", 6, -6)
	page.title:SetPoint("TOPRIGHT", -6, -6)
	page.title:SetJustifyH("LEFT")
	page.title:SetWordWrap(false)
	Skin:Font(page.title)
	page.info = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	page.info:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -4)
	page.info:SetPoint("TOPRIGHT", page.title, "BOTTOMRIGHT", 0, -4)
	page.info:SetJustifyH("LEFT")
	Skin:Font(page.info)
	page.list = Widgets.List(page)
	page.list:SetPoint("TOPLEFT", 0, -PAGE_TOP)
	page.list:SetPoint("BOTTOMRIGHT", -Widgets.BAR_ROOM, 2)
	-- (a page in parts, each a tab of its own over the list: a holiday's quests and its items)
	page.tabs = Widgets.Tabs(page, { { "quests", L["Quests"] }, { "items", L["Items"] } }, function(key)
		Browser:SetPageTab(key)
	end)
	page.tabs[1]:SetPoint("BOTTOMLEFT", page, "TOPLEFT", 4, -(PAGE_TABS_TOP - 2))
	page.tiers = Widgets.Tabs(page, { { "all", ns.DanpielUI.Text("All", "Все", "Alle", "Tous") }, { "T0", "T0" },
		{ "T0.5", "T0.5" }, { "T1", "T1" } }, function(key) Browser:SetPageTab(key) end)
	page.tiers[1]:SetPoint("BOTTOMLEFT", page, "TOPLEFT", 4, -(PAGE_TABS_TOP - 2))
	page.tiers.SetShown(false)
	page.tabs.SetShown(false)
	return page
end

-- The page's tabs: parts = { selected = key, labels = { [key] = text } } from the tab's Content, or
-- nil (none: the list right under the title).
local function ShowPageTabs(page, parts)
	page.tabs.SetShown(parts ~= nil and not parts.tiers)
	page.tiers.SetShown(parts and parts.tiers or false)
	if parts and parts.tiers then
		page.tiers.Select(parts.selected)
	elseif parts then
		for key, text in pairs(parts.labels or {}) do
			page.tabs.SetLabel(key, text)
		end
		page.tabs.Select(parts.selected)
	end
	page.list:SetPoint("TOPLEFT", 0, -(parts and PAGE_TABS_TOP or PAGE_TOP))
end

-- The previews of the lists' two looks: rows across the list, or cells side by side.
local function DrawTable(canvas, w)
	local UI = ns.DanpielUI
	for i = 0, 3 do
		local y = 2 + i * 12
		UI:PreviewBar(canvas, 0, y, 8, 8, .75, true)
		UI:PreviewBar(canvas, 13, y + 2, w - 13 - 22, 4, .32)
		UI:PreviewBar(canvas, w - 14, y + 2, 14, 4, .18)
	end
end

local function DrawGrid(canvas, w)
	local UI = ns.DanpielUI
	local cell = math.floor((w - 8) / 3)
	for row = 0, 2 do
		for col = 0, 2 do
			local x, y = col * (cell + 4), 2 + row * 16
			UI:PreviewBar(canvas, x, y, 8, 8, .75, true)
			UI:PreviewBar(canvas, x + 11, y + 1, cell - 11, 3, .32)
			UI:PreviewBar(canvas, x + 11, y + 6, math.floor((cell - 11) * .6), 2, .18)
		end
	end
end

-- Every setting, in sections, on dLootTable's page of the shared settings window (/daddons). A
-- section that works with another addon (OpenMap's maps) only while that addon is there.
local function CreateSettings(parent)
	local UI, T = ns.DanpielUI, ns.DanpielUI.Text
	local page = CreateFrame("Frame", nil, parent)
	local function Flag(key)
		return function()
			return ns.db[key]
		end, function(on)
			ns.db[key] = on
			ns.Fire("Settings")
			ns.Fire("Changed")
		end
	end
	local sections = {
		{ L["General"], nil, {
			{ L["Button on the minimap"], function()
				return not ns.db.minimap.hide
			end, function(on)
				ns.SetMinimapButton(on)
			end },
			{ L["Drop sources in item tooltips"], Flag("tooltip") },
			{ L["Alert when a favorite drops or is rolled for"], Flag("favoriteAlert") },
			{ L["The game's sell price line in item tooltips"], Flag("sellPrice") },
			{ T("Open at the dungeon you're in, at its nearest boss", "Открывать подземелье, в котором вы находитесь, на ближайшем боссе",
				"Den Dungeon öffnen, in dem du bist, beim nächsten Boss", "Ouvrir au donjon où vous êtes, au boss le plus proche"),
				function()
					return ns.db.openHere ~= false
				end, function(on)
					ns.db.openHere = on
				end },
		} },
		{ T("Lists", "Списки", "Listen", "Listes"), nil, {
			{ T("Item lists in all sections", "Вид списков предметов во всех разделах",
				"Gegenstandslisten in allen Bereichen", "Listes d'objets dans toutes les sections"),
				choice = {
					{ value = false, title = T("Table", "Таблица", "Tabelle", "Tableau"), draw = DrawTable },
					{ value = true, title = T("Grid", "Сетка", "Raster", "Grille"), draw = DrawGrid },
				},
				get = function()
					return ns.db.gridLoot and true or false
				end,
				set = function(grid)
					ns.db.gridLoot = grid or nil
					ns.Fire("Layout")
				end },
		} },
		{ L["Quests"], nil, {
			{ L["The other faction's quests and loot"], Flag("otherFaction") },
			{ L["Quests of other classes"], Flag("otherClasses") },
		} },
		{ "OpenMap", function()
			return ns.HasOpenMapAPI and ns.HasOpenMapAPI()
		end, {
			{ L["Loot table in OpenMap's Loot tab"], Flag("inOpenMap") },
			{ L["Loot beside OpenMap's dungeon maps"], Flag("dock") },
		} },
	}
	page.parts = {}
	for _, section in ipairs(sections) do
		local title = UI:Section(page, section[1])
		local checks = {}
		for _, option in ipairs(section[3]) do
			if option.choice then
				checks[#checks + 1] = UI:Choice(page, option[1], option.choice, option.get, option.set)
			else
				checks[#checks + 1] = UI:Switch(page, option[1], option[2], option[3])
			end
		end
		page.parts[#page.parts + 1] = { title = title, checks = checks, shown = section[2] }
	end
	page.credit = UI:Label(page, 11, UI.style.textDim[4])
	page.credit:SetText(L["Loot seen in WoW Forever: Efficient Games' EG Link (CC BY 4.0). Loot lists and quests: AllTheThings (MIT). Maps: Blizzard, through OpenMap."] .. "\n" .. ns.version)
	-- (the sections whose addon is there, one under another; each section's rows striped afresh)
	function page.Layout()
		local y = 0
		for _, part in ipairs(page.parts) do
			local on = not part.shown or part.shown() and true or false
			part.title:SetShown(on)
			for _, check in ipairs(part.checks) do
				check:SetShown(on)
			end
			if on then
				part.title:ClearAllPoints()
				part.title:SetPoint("TOPLEFT", 0, y)
				part.title:SetPoint("TOPRIGHT", 0, y)
				y = y - part.title:GetHeight() - 4
				for i, check in ipairs(part.checks) do
					check:ClearAllPoints()
					check:SetPoint("TOPLEFT", 0, y)
					check:SetPoint("TOPRIGHT", 0, y)
					check:SetStripe(i)
					y = y - check:GetHeight()
				end
				y = y - 10
			end
		end
		page.credit:ClearAllPoints()
		page.credit:SetPoint("TOPLEFT", 14, y - 6)
		page.credit:SetPoint("TOPRIGHT", -14, y - 6)
	end
	page:SetScript("OnShow", page.Layout)
	return page
end

function Browser:Create()
	local frame = CreateFrame("Frame", "dLootTableFrame", UIParent)
	self.frame = frame
	frame:SetFrameStrata("HIGH")
	frame:SetToplevel(true)
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:SetResizable(true)
	frame:SetClampedToScreen(true)
	if frame.SetResizeBounds then
		frame:SetResizeBounds(720, 440, 1800, 1300)
	end
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", function(f)
		f:StopMovingOrSizing()
		SavePlace(f)
	end)
	frame:Hide()
	table.insert(UISpecialFrames, "dLootTableFrame")
	RestorePlace(frame)
	Skin:Window(frame, ns.DanpielUI.Text("Loot tables", "Таблицы добычи", "Beutetabellen", "Tables de butin"))

	local defs = {}
	for _, key in ipairs(TABS) do
		defs[#defs + 1] = { key, ns.Providers[key].label }
	end
	frame.tabs = Widgets.Tabs(frame, defs, function(key)
		Browser:ClearSearch()
		Browser:SelectTab(key)
	end)
	-- (on their bottom edge, just above the lists: the game's tabs are taller than the flat ones)
	frame.tabs[1]:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", 14, -56)

	frame.search = Widgets.Search(frame, 220, L["Search everything"], function(text)
		Browser:OnSearch(text)
	end)
	-- (the items' names in the player's language asked for as soon as a search may come)
	frame.search:HookScript("OnEditFocusGained", function()
		ns.WarmItemNames()
	end)
	frame.search:SetPoint("TOPRIGHT", -14, -62)

	frame.nav = CreateFrame("Frame", nil, frame)
	frame.nav:SetPoint("TOPLEFT", 10, -TOP)
	frame.nav:SetPoint("BOTTOMLEFT", 10, BOTTOM)
	frame.nav:SetWidth(NAV_W)
	Skin:Inset(frame.nav)
	frame.navList = Widgets.List(frame.nav)
	frame.navList:SetPoint("TOPLEFT", 4, -4)
	frame.navList:SetPoint("BOTTOMRIGHT", -Widgets.BAR_ROOM, 4)

	frame.content = CreateFrame("Frame", nil, frame)
	frame.content:SetPoint("TOPLEFT", frame.nav, "TOPRIGHT", 6, 0)
	frame.content:SetPoint("BOTTOMRIGHT", -10, BOTTOM)
	Skin:Inset(frame.content)
	frame.instance = ns.InstanceView:Create(frame.content, false)
	frame.instance:SetPoint("TOPLEFT", 4, -4)
	frame.instance:SetPoint("BOTTOMRIGHT", -4, 4)
	frame.page = CreatePage(frame.content)
	frame.page:SetPoint("TOPLEFT", 4, -4)
	frame.page:SetPoint("BOTTOMRIGHT", -4, 4)

	frame.quality = Widgets.Button(frame, QualityText(), 180, function(button)
		local min, nextMin = ns.db.minQuality or 0, 0
		for i, q in ipairs(QUALITIES) do
			if q == min then
				nextMin = QUALITIES[i % #QUALITIES + 1]
			end
		end
		ns.db.minQuality = nextMin
		button:SetText(QualityText())
		Browser:Refresh()
	end)
	frame.quality:SetPoint("BOTTOMLEFT", 12, 9)
	frame.grouping = Widgets.Button(frame, GroupingText(), 200, function(_, mouseButton)
		Browser:StepGrouping(mouseButton == "RightButton" and -1 or 1)
		if GameTooltip:IsOwned(frame.grouping) then
			GroupingEnter(frame.grouping)
		end
	end)
	frame.grouping:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	frame.grouping:SetScript("OnEnter", GroupingEnter)
	frame.grouping:SetScript("OnLeave", GameTooltip_Hide)
	frame.grouping:SetPoint("LEFT", frame.quality, "RIGHT", 6, 0)

	frame.hint = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	-- (both ends on the buttons' middle line: 9 up, half of their 22)
	frame.hint:SetPoint("LEFT", frame.grouping, "RIGHT", 12, 0)
	frame.hint:SetPoint("RIGHT", frame, "BOTTOMRIGHT", -30, 20)
	frame.hint:SetJustifyH("RIGHT")
	frame.hint:SetWordWrap(false)
	frame.hint:SetText(L["~ before a chance: the classic loot table's figure, not yet seen in WoW Forever"])
	Skin:Font(frame.hint)

	local grip = CreateFrame("Button", nil, frame)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -4, 4)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:SetScript("OnMouseDown", function()
		frame:StartSizing("BOTTOMRIGHT")
	end)
	grip:SetScript("OnMouseUp", function()
		frame:StopMovingOrSizing()
		SavePlace(frame)
	end)

	frame:SetScript("OnShow", function()
		if PlaySound and SOUNDKIT then
			PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
		end
		Browser:Refresh()
		Browser:ShowLevelFit()
		ns.Fire("BrowserShown", true)
	end)
	frame:SetScript("OnHide", function()
		if PlaySound and SOUNDKIT then
			PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE)
		end
		ns.Fire("BrowserShown", false)
	end)

	ns.On("Changed", function()
		if frame:IsShown() then
			Browser:RefreshNav()
			if frame.page:IsShown() then
				Browser:ShowSelection(true)
			end
		end
	end)
	-- (more items' names in the player's language: the search finds them now)
	ns.On("ItemNames", function()
		if frame:IsShown() and Browser.searchText then
			Browser:ShowSelection(true)
		end
	end)
	ns.On("ResetWindow", function()
		RestorePlace(frame)
	end)
	Skin:OnLooks(function()
		if frame:IsShown() then
			Browser:Refresh()
		end
	end)
	self:BuildNavigation()
	self:SelectTab(ns.db.tab)
end

------------------------------------------------------------------------
-- What it shows
------------------------------------------------------------------------

function Browser:Provider()
	return ns.Providers[self.tab] or ns.Providers.dungeons
end

-- Whether the tab has key (one of its sub-sections' too).
function Browser:Known(key)
	if key == nil then
		return false
	end
	local provider = self:Provider()
	if provider.Resolve then
		return provider.Resolve(key) ~= nil
	end
	for _, entry in ipairs(provider.Nav("")) do
		if entry.key == key then
			return true
		end
	end
	return false
end

-- The settings: dLootTable's page of the settings window all of Danpiel's addons share (/daddons),
-- over this window (on), or put away (off: only when it's at dLootTable's page).
function Browser:ShowSettings(on)
	local UI = ns.DanpielUI
	if on then
		UI:Menu("dLootTable")
	elseif self:SettingsShown() then
		UI.frame:Hide()
	end
end

function Browser:SettingsShown()
	local UI = ns.DanpielUI
	return UI.frame and UI.frame:IsShown() and UI.active == "dLootTable" or false
end

-- The settings; again (they're up): put away.
function Browser:ToggleSettings()
	self:ShowSettings(not self:SettingsShown())
end

function Browser:SelectTab(tab)
	self:Remember()
	self.switching = true
	if not ns.Providers[tab] then
		tab = "dungeons"
	end
	self.tab = tab
	ns.db.tab = tab
	self.frame.tabs.Select(tab)
	local key = ns.db.selected[tab]
	if not self:Known(key) then
		-- (the first dungeon for the player's level, else the first entry)
		key = nil
		local first
		for _, entry in ipairs(self:Provider().Nav("")) do
			if entry.key ~= nil then
				first = first or entry.key
				if entry.fit then
					key = entry.key
					break
				end
			end
		end
		key = key or first
	end
	self:Select(key)
	self:ShowLevelFit()
	self.switching = nil
end

-- The dungeons (raids) for the player's level in sight without scrolling: the list scrolled to the
-- first of them (none: to the first still ahead), as the tab or the window opens. They're in order of
-- their lowest level, and coloured by how they sit with the player's (Lists.lua).
function Browser:ShowLevelFit()
	if not (self.frame and self:Provider().instances) then
		return
	end
	local list = self.frame.navList
	if not list:ScrollTo(function(entry)
		return entry.fit
	end) then
		list:ScrollTo(function(entry)
			return entry.level == "soon" or entry.level == "high"
		end)
	end
end

-- Opens key: in a tab with sub-sections, an entry's key opens its first sub-section (or the one
-- hint is in: a recipe, an item) and unfolds it under the entry, the others folded.
function Browser:Select(key, hint)
	self:Remember()
	self.overlay = nil
	local provider = self:Provider()
	local branch
	if provider.Resolve and key ~= nil then
		local page, under = provider.Resolve(key, hint)
		if page ~= nil then
			key, branch = page, under
		end
	end
	self.key = key
	self.branch = branch   -- (the entry the page is under)
	self.open = branch     -- (the entry unfolded in the list: that one, or none)
	self.recipes = nil     -- (the recipes' pages over it: ShowRecipe)
	ns.db.selected[self.tab] = key
	self:RefreshNav()
	self:ShowSelection()
end

-- A recipe's own page over the one shown (Views/Recipe.lua): what it makes, its reagents and what
-- they cost, where it's learnt. A reagent's recipe opens over that one; Back returns to the page
-- under each, the list at the recipe.
function Browser:ShowRecipe(recipe, prof)
	self.overlay = nil
	if not (recipe and prof) then
		return
	end
	if not self.frame then
		self:Create()
	end
	self.frame:Show()
	self:ClearSearch()
	self.recipes = self.recipes or {}
	local under = self.frame.page.title:GetText()
	table.insert(self.recipes, { recipe = recipe, prof = prof, under = under })
	self:ShowSelection()
end

function Browser:Back()
	local shown = self.recipes and table.remove(self.recipes)
	if self.recipes and #self.recipes == 0 then
		self.recipes = nil
	end
	self:ShowSelection()
	if shown and not self.recipes then
		self.frame.page.list:ScrollTo(function(entry)
			return entry.recipe == shown.recipe
		end)
	end
end

-- An entry with sub-sections clicked: unfolded at its first sub-section; the one whose page is
-- open, folded (the page stays) or unfolded again; from a search, back at its page, unfolded.
function Browser:Branch(key)
	local searching = self.searchText ~= nil
	self:ClearSearch()
	if self.branch ~= key then
		self:Select(key)
		return
	end
	self.open = (searching or self.open ~= key) and key or nil
	self:RefreshNav()
	if searching then
		self:ShowSelection()
	end
end

local function NavClick(entry)
	if entry.branch then
		Browser:Branch(entry.key)
	else
		Browser:ClearSearch()
		Browser:Select(entry.key)
	end
end

function Browser:RefreshNav()
	local entries = self:Provider().Nav("", self.open)
	for _, entry in ipairs(entries) do
		if entry.key ~= nil then
			if entry.branch then
				entry.folded = entry.key ~= self.open
				-- (folded with the page open under it: marked, as the page is)
				entry.selected = entry.folded and entry.key == self.branch
			else
				entry.selected = entry.key == self.key
			end
			if self:Provider().instances then entry.height = 26 end
			entry.onClick = NavClick
		end
	end
	self.frame.navList:SetEntries(entries, true)
	return entries
end

-- A part of the page (a holiday's quests or items), kept for the tab's next pages.
function Browser:SetPageTab(key)
	self.state[self.tab] = self.state[self.tab] or {}
	self.state[self.tab].part = key
	self:ShowSelection()
end

function Browser:ShowSelection(keep)
	local frame = self.frame
	ShowPageTabs(frame.page, nil)
	if self.overlay and not self.searchText then
		self:ShowOverlay(keep)
		return
	end
	if self.searchText then
		frame.instance:Hide()
		frame.page:Show()
		frame.page.title:SetText(L["Search: %s"]:format(self.searchText))
		frame.page.info:SetText(L["Click a result to open where it is"])
		frame.page.list:SetEntries(ns.SearchEntries(self.searchText, function(...)
			Browser:Open(...)
		end), keep)
		return
	end
	local recipe = self.recipes and self.recipes[#self.recipes]
	if recipe then
		frame.instance:Hide()
		frame.page:Show()
		local title, info, entries = ns.Views.RecipePage(recipe.recipe, recipe.prof, {
			text = recipe.under,
			go = function()
				Browser:Back()
			end,
		})
		frame.page.title:SetText(title)
		frame.page.info:SetText(info)
		frame.page.list:SetEntries(entries, keep)
		return
	end
	local provider = self:Provider()
	if provider.instances then
		frame.page:Hide()
		frame.instance:Show()
		local inst = self.key and ns.InstanceByKey(self.key)
		if inst then
			frame.instance:SetInstance(inst, keep)
		end
		return
	end
	frame.instance:Hide()
	frame.page:Show()
	self.state[self.tab] = self.state[self.tab] or {}
	local title, info, entries, parts = provider.Content(self.key, "", self.state[self.tab], function()
		Browser:ShowSelection(true)
	end)
	ShowPageTabs(frame.page, parts)
	frame.page.title:SetText(title or "")
	frame.page.info:SetText(info or "")
	frame.page.list:SetEntries(entries or {}, keep)
end

function Browser:Refresh()
	if not self.frame then
		return
	end
	self.frame.quality:SetText(QualityText())
	self.frame.grouping:SetText(GroupingText())
	self:RefreshNav()
	self:ShowSelection(true)
end

------------------------------------------------------------------------
-- Search
------------------------------------------------------------------------

-- text: folded (Widgets.Fold); a search from two letters on (not bytes: a Cyrillic letter is two).
function Browser:OnSearch(text)
	if text and text ~= "" then
		ns.WarmItemNames()
	end
	local searching = text and Widgets.Length(text) >= 2 and text or nil
	if searching == self.searchText then
		return
	end
	if searching then self.overlay = nil end
	self.searchText = searching
	self:ShowSelection()
end

function Browser:ClearSearch()
	if self.searchText or (self.frame and self.frame.search:GetText() ~= "") then
		self.searchText = nil
		self.frame.search:SetText("")
		self.frame.search:ClearFocus()
	end
end

-- Opens the window searching for text.
function Browser:Search(text)
	if not self.frame then
		self:Create()
	end
	self.frame:Show()
	self.frame.search:SetText(text or "")
end

------------------------------------------------------------------------
-- Opening
------------------------------------------------------------------------

-- Opens the window at a tab and what's in it (a boss's loot, a quest's chain, a recipe or an
-- item, on the sub-section they're in).
function Browser:Open(tab, key, boss, quest, recipe, item)
	self:Remember()
	self.opening = true
	self.overlay = nil
	if not self.frame then
		self:Create()
	end
	self.frame:Show()
	self:ClearSearch()
	if tab then
		self:SelectTab(tab)
	end
	if key ~= nil then
		if tab == "sets" and item then self.state.sets.part = "all" end
		self:Select(key, recipe or item)
		-- (a dungeon opened from elsewhere: in sight in the list, whatever its level)
		if self:Provider().instances then
			self.frame.navList:ScrollTo(function(entry)
				return entry.key == self.key
			end)
		end
	end
	self.opening = nil
	local view = self.frame.instance
	if boss and view:IsShown() then
		view:FocusBoss(boss)
	elseif quest and view:IsShown() then
		view.openQuests[quest] = true
		view:SetTab("quests")
		view.list:ScrollTo(function(entry)
			return ns.Views.IsQuestRow(entry, quest)
		end)
	elseif quest and tab then
		local state = self.state[tab]
		if state then
			state.open = state.open or {}
			state.open[quest] = true
			self:ShowSelection(true)
			self.frame.page.list:ScrollTo(function(entry)
				return ns.Views.IsQuestRow(entry, quest)
			end)
		end
	elseif recipe and self.frame.page:IsShown() then
		self.frame.page.list:ScrollTo(function(entry)
			return entry.recipe == recipe
		end)
	elseif item and self.frame.page:IsShown() then
		self.frame.page.list:ScrollTo(function(entry)
			return entry.item == item
		end)
	end
end

function Browser:Toggle(tab, key)
	if not self.frame then
		self:Create()
	end
	if self.frame:IsShown() and not tab then
		self.frame:Hide()
		return
	end
	if tab then
		self:Open(tab, key)
	elseif not (self.OpenHere and self:OpenHere()) then
		-- (in a dungeon: at it and its nearest boss, Locate.lua)
		self.frame:Show()
	end
end

function Browser:IsShown()
	return self.frame and self.frame:IsShown() or false
end

ns.DanpielUI:Register("dLootTable", ns.DanpielUI.Text("Loot tables", "Таблицы добычи", "Beutetabellen", "Tables de butin"), function(host)
	if not host.settings then
		local page = CreateSettings(host)
		page:ClearAllPoints()
		page:SetAllPoints(host)
		host.settings = page
	end
	host.settings:Show()
	host.settings.Layout()
end, { width = 704, height = 640, subtitle = ns.version, icon = "INV_Box_01" }) -- (every section with OpenMap's; the window scales it to its room)
