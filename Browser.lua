-- The browser: a window with a tab for each kind of list (dungeons, raids, professions, factions,
-- PvP, holidays), the tab's list on the left and what's chosen in it on the right, and a search
-- over everything. /dlt, the key binding or the addon compartment open it.

local _, ns = ...
local L = ns.L
local Skin = ns.Skin
local Widgets = ns.Widgets

local Browser = { state = {} }
ns.Browser = Browser

local TABS = { "dungeons", "raids", "professions", "factions", "pvp", "events" }
local WIDTH, HEIGHT = 900, 600
local NAV_W = 250
local TOP = 60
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
	page.list:SetPoint("TOPLEFT", 0, -46)
	page.list:SetPoint("BOTTOMRIGHT", -26, 2)
	return page
end

local function CreateSettings(frame, anchor)
	local box = CreateFrame("Frame", nil, frame, "BackdropTemplate")
	box:SetSize(360, 196)
	box:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 4)
	box:SetFrameLevel(frame:GetFrameLevel() + 30)
	box:EnableMouse(true)
	box:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 14,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	box:SetBackdropColor(0.06, 0.05, 0.04, 0.97)
	box:SetBackdropBorderColor(0.7, 0.7, 0.7, 0.9)
	Skin:Apply("Panel", box)
	local options = {
		{ "dock", L["Loot beside OpenMap's dungeon maps"] },
		{ "tooltip", L["Drop sources in item tooltips"] },
		{ "otherFaction", L["Quests of the other faction"] },
		{ "otherClasses", L["Quests of other classes"] },
	}
	local y = -10
	for _, option in ipairs(options) do
		local key = option[1]
		local check = Widgets.Check(box, option[2], function()
			return ns.db[key]
		end, function(on)
			ns.db[key] = on
			ns.Fire("Settings")
			ns.Fire("Changed")
		end)
		check:SetPoint("TOPLEFT", 10, y)
		y = y - 26
	end
	local credit = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	credit:SetPoint("TOPLEFT", 14, y - 6)
	credit:SetPoint("TOPRIGHT", -12, y - 6)
	credit:SetJustifyH("LEFT")
	credit:SetText(L["Loot seen in WoW Forever: Efficient Games' EG Link (CC BY 4.0). Classic loot tables: pfQuest / VMaNGOS. Quests: forever-db. Maps: Blizzard, through OpenMap."] .. "\n" .. ns.version)
	Skin:Font(credit)
	box:Hide()
	return box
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
	Skin:Window(frame, "dLootTable")

	local defs = {}
	for _, key in ipairs(TABS) do
		defs[#defs + 1] = { key, ns.Providers[key].label }
	end
	frame.tabs = Widgets.Tabs(frame, defs, function(key)
		Browser:ClearSearch()
		Browser:SelectTab(key)
	end)
	frame.tabs[1]:SetPoint("TOPLEFT", 14, -28)

	frame.search = Widgets.Search(frame, 220, L["Search everything"], function(text)
		Browser:OnSearch(text)
	end)
	frame.search:SetPoint("TOPRIGHT", -16, -32)

	frame.nav = CreateFrame("Frame", nil, frame)
	frame.nav:SetPoint("TOPLEFT", 10, -TOP)
	frame.nav:SetPoint("BOTTOMLEFT", 10, BOTTOM)
	frame.nav:SetWidth(NAV_W)
	Skin:Inset(frame.nav)
	frame.navList = Widgets.List(frame.nav)
	frame.navList:SetPoint("TOPLEFT", 4, -4)
	frame.navList:SetPoint("BOTTOMRIGHT", -26, 4)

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
	frame.settingsButton = Widgets.Button(frame, L["Settings"], 110, function()
		frame.settings:SetShown(not frame.settings:IsShown())
	end)
	frame.settingsButton:SetPoint("LEFT", frame.quality, "RIGHT", 6, 0)
	frame.settings = CreateSettings(frame, frame.quality)

	frame.hint = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	-- (both ends on the buttons' middle line: 9 up, half of their 22)
	frame.hint:SetPoint("LEFT", frame.settingsButton, "RIGHT", 12, 0)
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
		ns.Fire("BrowserShown", true)
	end)
	frame:SetScript("OnHide", function()
		if PlaySound and SOUNDKIT then
			PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE)
		end
		frame.settings:Hide()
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
	ns.On("ResetWindow", function()
		RestorePlace(frame)
	end)
	Skin:OnLooks(function()
		if frame:IsShown() then
			Browser:Refresh()
		end
	end)
	self:SelectTab(ns.db.tab)
end

------------------------------------------------------------------------
-- What it shows
------------------------------------------------------------------------

function Browser:Provider()
	return ns.Providers[self.tab] or ns.Providers.dungeons
end

function Browser:SelectTab(tab)
	if not ns.Providers[tab] then
		tab = "dungeons"
	end
	self.tab = tab
	ns.db.tab = tab
	self.frame.tabs.Select(tab)
	local entries = self:RefreshNav()
	local key = ns.db.selected[tab]
	local found = false
	for _, entry in ipairs(entries) do
		if entry.key ~= nil and entry.key == key then
			found = true
		end
	end
	if not found then
		key = nil
		for _, entry in ipairs(entries) do
			if entry.key ~= nil then
				key = entry.key
				break
			end
		end
	end
	self:Select(key)
end

function Browser:Select(key)
	self.key = key
	ns.db.selected[self.tab] = key
	self:RefreshNav()
	self:ShowSelection()
end

function Browser:RefreshNav()
	local entries = self:Provider().Nav("")
	for _, entry in ipairs(entries) do
		if entry.key ~= nil then
			entry.selected = entry.key == self.key
			entry.onClick = function(e)
				Browser:ClearSearch()
				Browser:Select(e.key)
			end
		end
	end
	self.frame.navList:SetEntries(entries, true)
	return entries
end

function Browser:ShowSelection(keep)
	local frame = self.frame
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
	local title, info, entries = provider.Content(self.key, "", self.state[self.tab], function()
		Browser:ShowSelection(true)
	end)
	frame.page.title:SetText(title or "")
	frame.page.info:SetText(info or "")
	frame.page.list:SetEntries(entries or {}, keep)
end

function Browser:Refresh()
	if not self.frame then
		return
	end
	self.frame.quality:SetText(QualityText())
	self:RefreshNav()
	self:ShowSelection(true)
end

------------------------------------------------------------------------
-- Search
------------------------------------------------------------------------

function Browser:OnSearch(text)
	local searching = text and #text >= 2 and text or nil
	if searching == self.searchText then
		return
	end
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

-- Opens the window at a tab and what's in it (a boss's loot, a quest's chain).
function Browser:Open(tab, key, boss, quest)
	if not self.frame then
		self:Create()
	end
	self.frame:Show()
	self:ClearSearch()
	if tab then
		self:SelectTab(tab)
	end
	if key ~= nil then
		self:Select(key)
	end
	local view = self.frame.instance
	if boss and view:IsShown() then
		view:FocusBoss(boss)
	elseif quest and view:IsShown() then
		view.openQuests[quest] = true
		view:SetTab("quests")
		view.list:ScrollTo(function(entry)
			return entry.quest == quest
		end)
	elseif quest and tab then
		local state = self.state[tab]
		if state then
			state.open = state.open or {}
			state.open[quest] = true
			self:ShowSelection(true)
		end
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
	else
		self.frame:Show()
	end
end

function Browser:IsShown()
	return self.frame and self.frame:IsShown() or false
end
