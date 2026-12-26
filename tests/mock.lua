-- A stand-in for the game's API, enough for dLootTable to load and build every view outside the game
-- (tests/run.lua). Frames remember what is set on them and run their scripts; any other method of
-- the game's (an upper-case name) is a no-op, and a template's children (frame.ScrollBar, b.Text)
-- are frames made the first time they are asked for. It proves the code runs, not how it looks.

Mock = {
	locale = "enUS",
	errors = {},
	messages = {},
	timers = {},
	tickers = {},
	eventFrames = {},
	tooltipCalls = {},
	shift = false,
	itemsLoaded = false,
}

local function Traceback(err)
	return debug.traceback(tostring(err), 2)
end

function Mock.Error(err)
	table.insert(Mock.errors, tostring(err))
end

-- fn(...) as the game runs a script: an error goes to the error handler, the rest go on.
function Mock.Call(fn, ...)
	local args, n = { ... }, select("#", ...)
	local ok, err = xpcall(function()
		return fn(unpack(args, 1, n))
	end, Traceback)
	if not ok then
		Mock.Error(err)
	end
	return ok
end

------------------------------------------------------------------------
-- Frames
------------------------------------------------------------------------

local Widget = {}
local meta = {}

meta.__index = function(self, key)
	local method = Widget[key]
	if method ~= nil then
		return method
	end
	if type(key) == "string" and key:match("^[A-Z]") then
		-- a template's child, or a method of the game's this stand-in doesn't model (a no-op)
		local child = Mock.Widget("Frame", nil, self, true)
		rawset(self, key, child)
		return child
	end
	return nil
end
meta.__call = function()
	return nil
end

function Mock.Widget(kind, name, parent, lazy)
	local w = setmetatable({
		__kind = kind,
		__name = name,
		__parent = parent,
		__shown = true,
		__scripts = {},
		__children = {},
		__points = {},
		__lines = {},
		__level = parent and (rawget(parent, "__level") or 0) + 1 or 1,
	}, meta)
	if parent and not lazy and rawget(parent, "__children") then
		table.insert(parent.__children, w)
	end
	if name then
		_G[name] = w
	end
	return w
end

local function Run(w, script, ...)
	local fn = w.__scripts[script]
	if fn then
		Mock.Call(fn, w, ...)
	end
end
Mock.Run = Run

local function FireShow(w)
	Run(w, "OnShow")
	for _, child in ipairs(w.__children) do
		if child.__shown then
			FireShow(child)
		end
	end
end

local function FireHide(w)
	Run(w, "OnHide")
	for _, child in ipairs(w.__children) do
		if child.__shown then
			FireHide(child)
		end
	end
end

function Widget:SetScript(script, fn)
	self.__scripts[script] = fn
end
function Widget:GetScript(script)
	return self.__scripts[script]
end
function Widget:HasScript()
	return true
end
function Widget:HookScript(script, fn)
	local before = self.__scripts[script]
	self.__scripts[script] = function(...)
		if before then
			before(...)
		end
		fn(...)
	end
end

function Widget:IsShown()
	return self.__shown
end
function Widget:IsVisible()
	if not self.__shown then
		return false
	end
	local parent = self.__parent
	if parent and rawget(parent, "__shown") ~= nil then
		return parent:IsVisible()
	end
	return true
end
function Widget:Show()
	if not self.__shown then
		self.__shown = true
		if self:IsVisible() then
			FireShow(self)
		end
	end
end
function Widget:Hide()
	if self.__shown then
		local visible = self:IsVisible()
		self.__shown = false
		if visible then
			FireHide(self)
		end
	end
end
function Widget:SetShown(shown)
	if shown then
		self:Show()
	else
		self:Hide()
	end
end

function Widget:GetParent()
	return self.__parent
end
function Widget:SetParent(parent)
	self.__parent = parent
end
function Widget:GetName()
	return self.__name
end
function Widget:GetObjectType()
	return self.__kind
end
function Widget:IsObjectType(kind)
	return self.__kind == kind
end
function Widget:GetChildren()
	return unpack(self.__children)
end
function Widget:GetRegions()
	return nil
end

function Widget:SetWidth(width)
	local old = self.__w
	self.__w = width
	if old ~= width then
		Run(self, "OnSizeChanged", width, self:GetHeight())
	end
end
function Widget:SetHeight(height)
	self.__h = height
end
function Widget:SetSize(width, height)
	self:SetWidth(width)
	self:SetHeight(height)
end
function Widget:GetWidth()
	if self.__w and self.__w > 0 then
		return self.__w
	end
	local parent = self.__parent
	return parent and rawget(parent, "__kind") and parent:GetWidth() - 20 or 800
end
function Widget:GetHeight()
	if self.__h and self.__h > 0 then
		return self.__h
	end
	local parent = self.__parent
	return parent and rawget(parent, "__kind") and parent:GetHeight() - 40 or 600
end
function Widget:GetSize()
	return self:GetWidth(), self:GetHeight()
end
function Widget:SetPoint(...)
	table.insert(self.__points, { ... })
end
function Widget:ClearAllPoints()
	self.__points = {}
end
function Widget:SetAllPoints()
end
function Widget:GetNumPoints()
	return #self.__points
end
function Widget:GetPoint(i)
	local point = self.__points[i or 1]
	if point then
		return unpack(point)
	end
end
function Widget:GetLeft()
	return 100
end
function Widget:GetRight()
	return 100 + self:GetWidth()
end
function Widget:GetTop()
	return 100 + self:GetHeight()
end
function Widget:GetBottom()
	return 100
end
function Widget:GetCenter()
	return 100 + self:GetWidth() / 2, 100 + self:GetHeight() / 2
end
function Widget:GetRect()
	return 100, 100, self:GetWidth(), self:GetHeight()
end
function Widget:GetScale()
	return 1
end
function Widget:GetEffectiveScale()
	return 1
end
function Widget:GetFrameLevel()
	return self.__level
end
function Widget:SetFrameLevel(level)
	self.__level = level
end
function Widget:GetFrameStrata()
	return self.__strata or "MEDIUM"
end
function Widget:SetFrameStrata(strata)
	self.__strata = strata
end
function Widget:IsMouseOver()
	return false
end
function Widget:IsMovable()
	return true
end
function Widget:GetAlpha()
	return 1
end

function Widget:CreateTexture(name)
	return Mock.Widget("Texture", name, self)
end
function Widget:CreateMaskTexture(name)
	return Mock.Widget("MaskTexture", name, self)
end
function Widget:CreateFontString(name)
	return Mock.Widget("FontString", name, self)
end
function Widget:CreateAnimationGroup(name)
	return Mock.Widget("AnimationGroup", name, self)
end
function Widget:CreateAnimation(kind, name)
	return Mock.Widget("Animation", name, self)
end

-- text
function Widget:SetText(text)
	self.__text = text
	if self.__kind == "EditBox" then
		Run(self, "OnTextChanged", false)
	end
end
function Widget:SetFormattedText(format, ...)
	self:SetText(format:format(...))
end
function Widget:GetText()
	if self.__kind == "EditBox" then
		return self.__text or ""
	end
	return self.__text
end
function Widget:GetStringHeight()
	return 14
end
function Widget:GetStringWidth()
	return #tostring(self.__text or "") * 6
end
Widget.GetUnboundedStringWidth = Widget.GetStringWidth
function Widget:GetFont()
	return "Fonts\\FRIZQT__.TTF", 12, ""
end
function Widget:GetTextColor()
	return 1, 1, 1, 1
end
function Widget:GetFontObject()
	return nil
end
function Widget:HasFocus()
	return false
end
function Widget:GetNumLetters()
	return #(self.__text or "")
end

-- buttons
function Widget:Click(button)
	if self.__enabled ~= false then
		Run(self, "OnClick", button or "LeftButton", false)
	end
end
function Widget:Enable()
	self.__enabled = true
end
function Widget:Disable()
	self.__enabled = false
end
function Widget:SetEnabled(enabled)
	self.__enabled = enabled and true or false
end
function Widget:IsEnabled()
	return self.__enabled ~= false
end
function Widget:SetChecked(checked)
	self.__checked = checked and true or false
end
function Widget:GetChecked()
	return self.__checked or false
end

-- scroll frames and sliders
function Widget:SetScrollChild(child)
	self.__scrollChild = child
end
function Widget:GetScrollChild()
	return self.__scrollChild
end
function Widget:SetVerticalScroll(value)
	self.__scroll = value
	Run(self, "OnVerticalScroll", value)
end
function Widget:GetVerticalScroll()
	return self.__scroll or 0
end
function Widget:GetVerticalScrollRange()
	local child = self.__scrollChild
	return child and math.max(0, child:GetHeight() - self:GetHeight()) or 0
end
function Widget:SetMinMaxValues(low, high)
	self.__min, self.__max = low, high
end
function Widget:GetMinMaxValues()
	return self.__min or 0, self.__max or 0
end
function Widget:SetValue(value)
	self.__value = value
	Run(self, "OnValueChanged", value, false)
end
function Widget:GetValue()
	return self.__value or 0
end

-- events
function Widget:RegisterEvent(event)
	Mock.eventFrames[self] = Mock.eventFrames[self] or {}
	Mock.eventFrames[self][event] = true
end
function Widget:UnregisterEvent(event)
	if Mock.eventFrames[self] then
		Mock.eventFrames[self][event] = nil
	end
end
function Widget:UnregisterAllEvents()
	Mock.eventFrames[self] = nil
end

function Mock.FireEvent(event, ...)
	for frame, events in pairs(Mock.eventFrames) do
		if events[event] then
			Run(frame, "OnEvent", event, ...)
		end
	end
end

-- tooltips
function Widget:SetOwner(owner)
	self.__owner = owner
	self:ClearLines()
end
function Widget:GetOwner()
	return self.__owner
end
function Widget:ClearLines()
	self.__lines = {}
	self.__item = nil
	Run(self, "OnTooltipCleared")
end
function Widget:AddLine(text)
	table.insert(self.__lines, tostring(text))
end
function Widget:AddDoubleLine(left, right)
	table.insert(self.__lines, tostring(left) .. " | " .. tostring(right))
end
function Widget:NumLines()
	return #self.__lines
end
function Widget:SetItemByID(id)
	self:ClearLines()
	self.__item = id
	self:AddLine("Item " .. id)
	for _, fn in ipairs(Mock.tooltipCalls) do
		Mock.Call(fn, self, { type = 0, id = id })
	end
	Run(self, "OnTooltipSetItem")
end
function Widget:SetHyperlink(link)
	local id = tostring(link):match("item:(%d+)")
	if id then
		self:SetItemByID(tonumber(id))
	else
		self:ClearLines()
		self:AddLine(link)
	end
end
function Widget:GetItem()
	if self.__item then
		return "Item " .. self.__item, "|cffffffff|Hitem:" .. self.__item .. "::::::::60:::::|h[Item]|h|r"
	end
end

------------------------------------------------------------------------
-- The game's functions
------------------------------------------------------------------------

local function noop() end

local function Namespace(functions)
	return setmetatable(functions, {
		__index = function()
			return noop
		end,
	})
end

function CreateFrame(kind, name, parent, template)
	local frame = Mock.Widget(kind, name, parent)
	frame.__template = template
	if template == "MinimalTabTemplate" then
		frame:SetHeight(37)   -- (the game's: its art and its label along the bottom)
	end
	return frame
end

UIParent = Mock.Widget("Frame", "UIParent")
UIParent:SetSize(1920, 1080)
GameTooltip = Mock.Widget("GameTooltip", "GameTooltip", UIParent)
GameTooltip.__shown = false
ItemRefTooltip = Mock.Widget("GameTooltip", "ItemRefTooltip", UIParent)
ItemRefTooltip.__shown = false
Minimap = Mock.Widget("Frame", "Minimap", UIParent)
Minimap:SetSize(140, 140)
function GetMinimapShape()
	return Mock.minimapShape or "ROUND"
end
DEFAULT_CHAT_FRAME = {
	AddMessage = function(_, text)
		table.insert(Mock.messages, text)
	end,
}

function GetLocale()
	return Mock.locale
end
function geterrorhandler()
	return Mock.Error
end
function strtrim(s)
	return (tostring(s):match("^%s*(.-)%s*$"))
end
function wipe(t)
	for key in pairs(t) do
		t[key] = nil
	end
	return t
end
function Mixin(object, ...)
	for i = 1, select("#", ...) do
		for key, value in pairs((select(i, ...))) do
			object[key] = value
		end
	end
	return object
end
function hooksecurefunc(a, b, c)
	local t, name, fn = a, b, c
	if type(a) == "string" then
		t, name, fn = _G, a, b
	end
	local before = t[name]
	t[name] = function(...)
		local r = { before(...) }
		fn(...)
		return unpack(r)
	end
end
function GetTime()
	return os.clock()
end
function debugprofilestop()
	return os.clock() * 1000
end
Mock.now = 1800000000
function time()
	return Mock.now
end
strmatch = string.match
function strsplit(sep, s)
	local out = {}
	for part in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do
		out[#out + 1] = part
	end
	return unpack(out)
end

-- values the game hands over as secrets (in an instance or a fight): Mock.secrets[value] = true
Mock.secrets = {}
function issecretvalue(value)
	return value ~= nil and Mock.secrets[value] == true
end

-- the boss frames' units and the loot window: Mock.bossUnits = { guid, ... }, Mock.loot = { { item =,
-- quality =, sources = { guid, ... } }, ... } (item nil: money)
Mock.bossUnits = {}
Mock.loot = {}
function UnitGUID(unit)
	local i = tonumber(unit:match("^boss(%d+)$") or "")
	return i and Mock.bossUnits[i]
end
function GetNumLootItems()
	return #Mock.loot
end
function GetLootSlotLink(slot)
	local s = Mock.loot[slot]
	return s and s.item and ("|cffa335ee|Hitem:%d::::::::60:::::|h[x]|h|r"):format(s.item)
end
function GetLootSlotInfo(slot)
	local s = Mock.loot[slot]
	return 134400, "x", 1, nil, s and s.quality or 1
end
function GetLootSourceInfo(slot)
	local s = Mock.loot[slot]
	local out = {}
	for _, guid in ipairs(s and s.sources or {}) do
		out[#out + 1] = guid
		out[#out + 1] = 1
	end
	return unpack(out)
end

bit = {
	band = function(a, b)
		local result, value = 0, 1
		while a > 0 and b > 0 do
			if a % 2 == 1 and b % 2 == 1 then
				result = result + value
			end
			a, b, value = math.floor(a / 2), math.floor(b / 2), value * 2
		end
		return result
	end,
	lshift = function(a, n)
		return a * 2 ^ n
	end,
}

function CreateFont(name)
	return Mock.Widget("Font", name)
end
for _, name in ipairs({ "GameFontNormal", "GameFontNormalSmall", "GameFontNormalLarge", "GameFontHighlight",
	"GameFontHighlightSmall", "GameFontDisable", "GameFontDisableSmall" }) do
	CreateFont(name)
end
function GetCursorPosition()
	return 500, 400
end

BackdropTemplateMixin = {}
NineSliceUtil = { ApplyLayoutByName = noop, ApplyLayout = noop }
UISpecialFrames = {}
SlashCmdList = {}
SOUNDKIT = { IG_CHARACTER_INFO_OPEN = 1, IG_CHARACTER_INFO_CLOSE = 2, IG_CHARACTER_INFO_TAB = 3 }
PlaySound = noop
MISCELLANEOUS = "Miscellaneous"
for i = 1, 8 do
	_G["FACTION_STANDING_LABEL" .. i] = ({ "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" })[i]
end
ITEM_QUALITY_COLORS = {}
for q = 0, 7 do
	ITEM_QUALITY_COLORS[q] = { r = 1, g = 1, b = 1, hex = "|cffffffff", color = { GenerateHexColor = function() return "ffffffff" end } }
end

function IsShiftKeyDown()
	return Mock.shift
end
function IsModifiedClick()
	return false
end
function HandleModifiedItemClick()
	return false
end
ChatEdit_InsertLink = noop
ResetCursor = noop
ShowInspectCursor = noop
function GameTooltip_Hide()
	GameTooltip:Hide()
end
-- (a texture keeps what it was given: a file, or a creature's portrait as "portrait:<look>")
function Widget:SetTexture(texture)
	self.__texture = texture
end
function Widget:GetTexture()
	return self.__texture
end
-- (a drop-down list: its menu's entries as made last, .items[i] = { text, chosen, click })
function Widget:SetupMenu(generator)
	self.__menu = generator
	self:GenerateMenu()
end
function Widget:GenerateMenu()
	if not self.__menu then
		return
	end
	local root = { items = {} }
	function root:CreateRadio(text, chosen, click, data)
		table.insert(self.items, { text = text, chosen = chosen, click = click, data = data })
	end
	self.__menu(self, root)
	self.items = root.items
end
-- (a texture with a mask refuses tex coords, as the game does)
function Widget:SetMask(mask)
	self.__mask = mask ~= "" and mask or nil
end
function Widget:AddMaskTexture(mask)
	self.__mask = mask
end
function Widget:SetTexCoord(...)
	if self.__mask then
		error("Texture:SetTextCoord(): Cannot set tex coords when texture has mask.", 2)
	end
	self.__texCoord = { ... }
end
function SetPortraitTextureFromCreatureDisplayID(texture, look)
	texture.__texture = "portrait:" .. look
end
function GetQuestDifficultyColor()
	return { r = 1, g = 0.8, b = 0 }
end
function UnitFactionGroup()
	return "Alliance", "Alliance"
end
-- (a test's own class: Mock.class = { name, file, ID })
function UnitClass()
	if Mock.class then
		return unpack(Mock.class)
	end
	return "Warrior", "WARRIOR", 1
end
function UnitLevel()
	return Mock.level or 40
end
function UnitRace()
	return "Human", "Human", 1
end
function GetRealZoneText()
	return nil
end

function InCombatLockdown()
	return Mock.combat or false
end

C_Timer = {
	After = function(_, fn)
		table.insert(Mock.timers, fn)
	end,
	NewTicker = function(_, fn)
		local ticker = { fn = fn }
		function ticker:Cancel()
			self.cancelled = true
		end
		table.insert(Mock.tickers, ticker)
		return ticker
	end,
}

-- Runs what C_Timer.After queued (and what that queued), and each live ticker once.
function Mock.RunTimers()
	for _ = 1, 20 do
		local queue = Mock.timers
		if #queue == 0 then
			break
		end
		Mock.timers = {}
		for _, fn in ipairs(queue) do
			Mock.Call(fn)
		end
	end
	for _, ticker in ipairs(Mock.tickers) do
		if not ticker.cancelled then
			Mock.Call(ticker.fn, ticker)
		end
	end
end

-- the calendar: today (12 December 2026) and its holidays (Mock.holidays = { "Darkmoon Faire", ... }),
-- the calendar turned Mock.calendarShift months from today
C_DateAndTime = Namespace({
	GetCurrentCalendarTime = function()
		return { year = 2026, month = 12, monthDay = 12, weekday = 7, hour = 12, minute = 0 }
	end,
})
C_Calendar = Namespace({
	OpenCalendar = function()
		Mock.calendarOpened = (Mock.calendarOpened or 0) + 1
	end,
	GetMonthInfo = function(offset)
		local m = 12 + (Mock.calendarShift or 0) + (offset or 0) - 1
		return { month = m % 12 + 1, year = 2026 + math.floor(m / 12), numDays = 31, firstWeekday = 3 }
	end,
	GetNumDayEvents = function(offset, day)
		if offset ~= -(Mock.calendarShift or 0) or day ~= 12 then
			return 0
		end
		return #(Mock.holidays or {})
	end,
	GetDayEvent = function(offset, day, i)
		local title = offset == -(Mock.calendarShift or 0) and day == 12 and (Mock.holidays or {})[i]
		return title and { title = title, calendarType = "HOLIDAY" } or nil
	end,
})

-- (the addons in the AddOns folder, on or not)
Mock.installed = { dLootTable = true, OpenMap = true }
C_AddOns = Namespace({
	GetAddOnMetadata = function(_, field)
		return field == "Version" and "1.0.0" or nil
	end,
	DoesAddOnExist = function(name)
		return Mock.installed[name] == true
	end,
})

local function ItemQuality(id)
	local ns = Mock.ns
	return ns and ns.ItemQuality and ns.ItemQuality[id] or 2
end

C_Item = Namespace({
	GetItemInfo = function(id)
		id = tonumber(id)
		if not id or (not Mock.itemsLoaded and id % 3 == 0) then
			return nil
		end
		local name = "Item " .. id
		return name, "|cffffffff|Hitem:" .. id .. "::::::::60:::::|h[" .. name .. "]|h|r", ItemQuality(id), 30, 25, "Armor", "Cloth", 1, "INVTYPE_CHEST", 134400, 100
	end,
	-- (every kind of item the loot groups sort, by the ID: weapons, quest items, rings, recipes, cloth,
	-- chest armour)
	GetItemInfoInstant = function(id)
		id = tonumber(id) or 0
		-- (a test's own armour: Mock.armour[id] = its subclass, 1 cloth to 4 plate, 6 a shield .. 9 a
		-- totem; 0 not armour; or { subclass, where it's worn })
		local armour = Mock.armour and Mock.armour[id]
		local worn = "INVTYPE_CHEST"
		if type(armour) == "table" then
			armour, worn = armour[1], armour[2]
		end
		if armour == 0 then
			return id, "Miscellaneous", "Junk", "", 134400, 15, 0
		elseif armour then
			local names = { "Cloth", "Leather", "Mail", "Plate", "Cosmetic", "Shields", "Librams", "Idols", "Totems" }
			return id, "Armor", names[armour], worn, 134400, 4, armour
		end
		local kind = id % 7
		if kind == 1 then
			return id, "Weapon", "Daggers", "INVTYPE_WEAPONMAINHAND", 134400, 2, 15
		elseif kind == 2 then
			return id, "Quest", "Quest", "", 134400, 12, 0
		elseif kind == 3 then
			return id, "Armor", "Miscellaneous", "INVTYPE_FINGER", 134400, 4, 0
		elseif kind == 4 then
			return id, "Recipe", "Tailoring", "", 134400, 9, 2
		elseif kind == 5 then
			return id, "Trade Goods", "Cloth", "", 134400, 7, 5
		end
		return id, "Armor", "Cloth", "INVTYPE_CHEST", 134400, 4, 1
	end,
	-- (a subclass's name: only Cloth's, the others' from the items themselves)
	GetItemSubClassInfo = function(classID, subClassID)
		if classID == 7 and subClassID == 5 then
			return "Cloth", false
		end
		return nil
	end,
	GetItemIconByID = function()
		return 134400
	end,
	IsItemDataCachedByID = function(id)
		return Mock.itemsLoaded or id % 3 ~= 0
	end,
	RequestLoadItemDataByID = function(id)
		Mock.itemRequests = Mock.itemRequests or {}
		Mock.itemRequests[#Mock.itemRequests + 1] = id
	end,
})
ITEM_MIN_LEVEL = "Requires Level %d"
INVTYPE_CHEST = "Chest"
INVTYPE_FINGER = "Finger"
INVTYPE_WEAPONMAINHAND = "Main Hand"

C_QuestLog = Namespace({
	IsQuestFlaggedCompleted = function(id)
		return id % 5 == 0
	end,
	GetLogIndexForQuestID = function(id)
		return id % 7 == 0 and 1 or nil
	end,
	GetTitleForQuestID = function(id)
		return id % 2 == 0 and ("Quest " .. id) or nil
	end,
	RequestLoadQuestByID = noop,
})

C_Reputation = Namespace({
	GetFactionDataByID = function(id)
		if id % 2 == 0 then
			return { name = "Faction " .. id, reaction = 5 }
		end
		return nil
	end,
})

C_TooltipInfo = Namespace({
	GetHyperlink = function(link)
		local id = link:match("Creature%-0%-0%-0%-0%-(%d+)")
		return { lines = { { leftText = "Creature " .. tostring(id) } } }
	end,
})

C_Spell = Namespace({
	GetSpellName = function(id)
		return "Spell " .. id
	end,
	GetSpellTexture = function()
		return 136243
	end,
})

C_Map = Namespace({
	GetMapInfo = function(id)
		return { mapID = id, name = "Map " .. id }
	end,
	-- (a test's own zones: Mock.areas[id] = its name)
	GetAreaInfo = function(id)
		return Mock.areas and Mock.areas[id]
	end,
	CanSetUserWaypointOnMap = function()
		return true
	end,
	SetUserWaypoint = noop,
})
C_SuperTrack = Namespace({})
UiMapPoint = { CreateFromCoordinates = function() return {} end }

Enum = { TooltipDataType = { Item = 0 }, TooltipDataLineType = { SellPrice = 11 } }
Mock.linePreCalls = {}
TooltipDataProcessor = {
	AddTooltipPostCall = function(kind, fn)
		if kind == 0 then
			table.insert(Mock.tooltipCalls, fn)
		end
	end,
	AddLinePreCall = function(lineType, fn)
		Mock.linePreCalls[lineType] = Mock.linePreCalls[lineType] or {}
		table.insert(Mock.linePreCalls[lineType], fn)
	end,
}
-- whether the game would leave a line of that type out of a tooltip: a pre-call returned true
function Mock.LineTaken(tooltip, lineType, lineData)
	for _, fn in ipairs(Mock.linePreCalls[lineType] or {}) do
		local ok, taken = xpcall(function()
			return fn(tooltip, lineData or { type = lineType })
		end, Traceback)
		if not ok then
			Mock.Error(taken)
		elseif taken then
			return true
		end
	end
	return false
end

------------------------------------------------------------------------
-- The addons dLootTable works with, when a test asks for them
------------------------------------------------------------------------

-- EllesmereUI's skin API: every primitive accepted and counted.
function Mock.EllesmereUI()
	local calls = {}
	local S = setmetatable({
		GetAccentColor = function()
			return 0.05, 0.82, 0.62
		end,
		GetFont = function()
			return "Fonts\\FRIZQT__.TTF"
		end,
		OnLooksChanged = function(fn)
			Mock.looksChanged = fn
		end,
		IsEnabled = function()
			return true
		end,
		White = "Interface\\Buttons\\WHITE8X8",
	}, {
		__index = function(_, key)
			return function()
				calls[key] = (calls[key] or 0) + 1
			end
		end,
	})
	EllesmereUI = {
		RegisterSkin = function(name, fn)
			Mock.skin = { name = name, fn = fn, S = S, calls = calls }
		end,
		ELLESMERE_GREEN = { r = 0.05, g = 0.82, b = 0.62 },
		GetFontPath = function()
			return "Interface\\AddOns\\EllesmereUI\\media\\fonts\\Expressway.ttf"
		end,
		GetFontOutlineFlag = function()
			return ""
		end,
	}
end

-- LibStub with LibDataBroker and LibDBIcon (brought by other addons): what they were given.
function Mock.LibDBIcon()
	local libs = {}
	local icon = { buttons = {} }
	Mock.dbicon = icon
	libs["LibDataBroker-1.1"] = {
		NewDataObject = function(_, name, object)
			icon.object = object
			return object
		end,
	}
	libs["LibDBIcon-1.0"] = icon
	function icon:Register(name, object, db)
		assert(type(name) == "string" and type(object) == "table" and type(db) == "table")
		self.buttons[name] = { object = object, db = db, shown = not db.hide }
	end
	function icon:Show(name)
		self.buttons[name].shown = true
	end
	function icon:Hide(name)
		self.buttons[name].shown = false
	end
	-- (a LibStub as new as the real one, so the one the libraries bring keeps it and adds to it)
	local minors = {}
	LibStub = setmetatable({ minor = 2, libs = libs, minors = minors }, {
		__call = function(_, major, silent)
			if not libs[major] and not silent then
				error("no " .. major)
			end
			return libs[major], minors[major]
		end,
	})
	function LibStub:NewLibrary(major, minor)
		minor = assert(tonumber(strmatch(tostring(minor), "%d+")), "minor version must be a number")
		local old = minors[major]
		if old and old >= minor then
			return nil
		end
		minors[major], libs[major] = minor, libs[major] or {}
		return libs[major], old
	end
	function LibStub:GetLibrary(major, silent)
		return self(major, silent)
	end
	function LibStub:IterateLibraries()
		return pairs(libs)
	end
end

-- OpenMap: its API, the world map and its own dungeon view showing `inst`.
function Mock.OpenMap(inst)
	local om = { toggles = {}, callbacks = {} }
	Mock.om = om
	WorldMapFrame = Mock.Widget("Frame", "WorldMapFrame", UIParent)
	WorldMapFrame:SetSize(1000, 700)
	WorldMapFrame.__shown = false
	local view = Mock.Widget("Frame", "OpenMapDungeonView", WorldMapFrame)
	view.inst = inst
	OpenMapAPI = {
		major = 1,
		version = 6,
		RegisterMenuToggle = function(owner, spec)
			assert(type(owner) == "string" and type(spec.id) == "string" and type(spec.label) == "string")
			assert(type(spec.get) == "function" and type(spec.set) == "function")
			om.toggles[spec.id] = spec
		end,
		RefreshMenuToggles = function()
			om.refreshed = (om.refreshed or 0) + 1
		end,
		RegisterDungeonSection = function(owner, fn)
			om.section = fn
			om.sections = (om.sections or 0) + 1
		end,
		RegisterCallback = function(owner, event, fn)
			om.callbacks[event] = function(...)
				return fn(event, ...)
			end
		end,
	}
end
