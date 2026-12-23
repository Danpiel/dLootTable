-- OpenMap (docs/api.md in its repository): dLootTable's buttons in its menu and on its tray, a section
-- on its dungeon maps (each boss's best drops, in its Bosses tab), the dungeon's whole loot table in
-- its panel's Loot tab, and (when switched on) a panel beside its dungeon map with the loot and quests.
--
-- The Loot tab: OpenMap's API has no way in, and the tab shows only a pointer to another addon, so
-- while it's the tab shown our list takes the place of the panel's own (its scroll frame hidden, put
-- back as soon as another tab is chosen or the map closes). OpenMap itself isn't changed: its frames
-- are only read, and the panel's list hidden and shown.
--
-- OpenMap draws WoW Forever's dungeon maps itself, in a frame of its own (OpenMapDungeonView), and
-- doesn't tell other addons when it shows one (OpenMap_DungeonMapShown is for the game's own
-- dungeon maps, which WoW Forever has none of). So while the world map is open the panel looks,
-- a few times a second, at whether that frame is up and which dungeon it shows (its `inst`: the
-- instance's map ID and English name). Everything read from OpenMap is checked before use: a
-- change there leaves the panel hidden, never an error.

local _, ns = ...
local L = ns.L
local Skin = ns.Skin
local Widgets = ns.Widgets

local Dock = {}
ns.Dock = Dock

local Section   -- (below: our section on OpenMap's dungeon maps)
local Pins = { ours = {} }   -- (below: with OpenMap's boss pins)
ns.Pins = Pins

local WIDTH = 350
local TICK = 0.3

------------------------------------------------------------------------
-- Which of our instances OpenMap shows
------------------------------------------------------------------------

local function Words(text)
	local words = {}
	for word in tostring(text or ""):lower():gmatch("[%w']+") do
		if word ~= "the" and word ~= "of" then
			words[word] = true
		end
	end
	return words
end

local function Overlap(a, b)
	local n = 0
	for word in pairs(a) do
		if b[word] then
			n = n + 1
		end
	end
	return n
end

-- mapID (0 or nil when OpenMap doesn't know it), name (English or the player's language), levels.
local function Match(mapID, name, minLevel, maxLevel)
	local best, bestScore = nil, 0
	local words = Words(name)
	for _, inst in ipairs(ns.Instances) do
		if not inst.world then
			local score = 0
			if mapID and mapID > 0 and inst.map == mapID then
				score = score + 50
			end
			local local_ = ns.InstanceName(inst)
			if name and (name == inst.name or name == local_) then
				score = score + 40
			end
			score = score + 4 * math.max(Overlap(words, Words(inst.name)), Overlap(words, Words(local_)))
			if minLevel and maxLevel and minLevel == inst.min and maxLevel == inst.max then
				score = score + 2
			end
			if score > bestScore then
				best, bestScore = inst, score
			end
		end
	end
	return bestScore >= 8 and best or nil
end
ns.MatchInstance = Match

-- OpenMap's dungeon view's instance record { mapID, englishName, raid, min, max }, while it shows,
-- and the view.
local function ShownInOpenMap()
	local view = _G.OpenMapDungeonView
	if type(view) ~= "table" or type(view.IsVisible) ~= "function" or not view:IsVisible() then
		return nil
	end
	local inst = rawget(view, "inst")
	if type(inst) ~= "table" or type(inst[2]) ~= "string" then
		return nil
	end
	return inst, view
end

-- The wings OpenMap names by a floor of theirs (its WING_FLOORS the other way round), for a view
-- whose floors don't say their wing themselves.
local FLOOR_WINGS = {
	["Warpwood Quarter"] = "Dire Maul - East", ["Capital Gardens"] = "Dire Maul - West", ["Gordok Commons"] = "Dire Maul - North",
	Graveyard = "Scarlet Monastery - Graveyard", Library = "Scarlet Monastery - Library",
	Armory = "Scarlet Monastery - Armory", Cathedral = "Scarlet Monastery - Cathedral",
}

local function Has(list, value)
	for _, v in ipairs(list or {}) do
		if v == value then
			return true
		end
	end
	return false
end

-- The wing of base (our instance for the dungeon OpenMap shows) whose bosses are on the floor shown:
-- OpenMap opens a wing at its floor, and the arrows over its map go through the whole dungeon's
-- floors (Scarlet Monastery: Graveyard, Library, Armory, Cathedral). Our wings know their floors
-- by number in OpenMap's own maps of the game's dungeons (its DungeonMaps.lua, the view's "blizzard"
-- floors); else the floor's wing by name; else base.
local function WingOnFloor(base, view)
	if not base or type(view) ~= "table" then
		return base
	end
	local floor = tonumber(rawget(view, "floor"))
	local floors = rawget(view, "floors")
	if not floor or type(floors) ~= "table" then
		return base
	end
	if rawget(view, "source") == "blizzard" and base.map and base.map > 0 then
		if Has(base.floors, floor) then
			return base
		end
		for _, inst in ipairs(ns.Instances) do
			if inst.map == base.map and not inst.world and Has(inst.floors, floor) then
				return inst
			end
		end
	end
	local f = floors[floor]
	local wing = type(f) == "table" and (rawget(f, "wing") or FLOOR_WINGS[rawget(f, "name") or ""])
	if type(wing) == "string" then
		local inst = Match(base.map, wing)
		if inst and inst.map == base.map then
			return inst
		end
	end
	return base
end
ns.WingOnFloor = WingOnFloor

------------------------------------------------------------------------
-- In OpenMap's own panel: its Loot tab
------------------------------------------------------------------------

local Embed = {}
ns.Embed = Embed

-- The tab OpenMap's dungeon panel shows: as its FillSide chooses it, from its settings (the tab last
-- chosen, else the first it has).
local function SideTab(view)
	local saved = rawget(_G, "OpenMapDB")
	local db = type(saved) == "table" and type(saved.worldmap) == "table" and saved.worldmap
	if not db then
		return nil
	end
	local floors = rawget(view, "floors")
	local shown = { bosses = db.dungeonBosses, quests = db.dungeonQuests, loot = true,
		floors = type(floors) == "table" and #floors > 1 }
	local tab = db.dungeonTab
	if not shown[tab] then
		tab = shown.floors and "floors" or shown.bosses and "bosses" or shown.quests and "quests" or "loot"
	end
	return tab
end

-- The panel (beside the map, or in the quest log's place) and its list's scroll frame.
local function SidePanel(view)
	local side = type(view) == "table" and rawget(view, "side")
	local scroll = type(side) == "table" and rawget(side, "scroll")
	if type(scroll) ~= "table" or type(scroll.GetParent) ~= "function" or type(side.IsVisible) ~= "function" then
		return nil
	end
	return side, scroll
end
Embed.SidePanel = SidePanel

function Embed:Check(view, inst)
	local side, scroll = SidePanel(view)
	if not (inst and side and ns.db.inOpenMap and side:IsVisible() and SideTab(view) == "loot") then
		self:Hide()
		return
	end
	local box = scroll:GetParent()
	local frame = self.frame
	if not frame then
		frame = CreateFrame("Frame", nil, box)
		frame.view = ns.InstanceView:Create(frame, true, true)
		frame.view:SetAllPoints()
		self.frame = frame
		Skin:OnLooks(function()
			if frame:IsShown() and Embed.inst then
				frame.view:SetInstance(Embed.inst, true)
			end
		end)
	elseif frame:GetParent() ~= box then
		frame:SetParent(box)
	end
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", scroll, "TOPLEFT", 0, 0)
	frame:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 0, 0)
	-- (over the panel's list, under its rim: OpenMap puts that 30 over the list)
	frame:SetFrameLevel(box:GetFrameLevel() + 20)
	if scroll:IsShown() then
		scroll:Hide()
	end
	self.scroll = scroll
	if inst ~= self.inst or not frame:IsShown() then
		self.inst = inst
		frame:Show()
		frame.view:SetInstance(inst)
	end
end

function Embed:Hide()
	if self.frame then
		self.frame:Hide()
	end
	if self.scroll then
		self.scroll:Show()
		self.scroll = nil
	end
	self.inst = nil
end

------------------------------------------------------------------------
-- The panel beside the map
------------------------------------------------------------------------

function Dock:Create()
	local map = _G.WorldMapFrame
	local frame = CreateFrame("Frame", "dLootTableDock", map)
	self.frame = frame
	if frame.SetIgnoreParentScale then
		-- (the world map's window may be scaled down: the panel keeps the interface's own scale)
		frame:SetIgnoreParentScale(true)
		frame:SetScale(UIParent:GetEffectiveScale())
	end
	frame:SetWidth(WIDTH)
	frame:SetFrameLevel(math.min(map:GetFrameLevel() + 700, 9900))
	frame:EnableMouse(true)
	local _, close = Skin:Window(frame, "dLootTable")
	close:SetScript("OnClick", function()
		-- (closed for that dungeon, all its wings, until its map is put away)
		Dock.closedFor = Dock.openMapInst or Dock.inst
		frame:Hide()
	end)
	frame.view = ns.InstanceView:Create(frame, true)
	frame.view:SetPoint("TOPLEFT", 8, -24)
	frame.view:SetPoint("BOTTOMRIGHT", -6, 8)
	frame.open = Widgets.Button(frame.view, L["In the window"], 100, function()
		local inst = Dock.inst
		if inst and ns.Browser then
			ns.Browser:Open(inst.raid and "raids" or "dungeons", ns.InstanceKey(inst))
		end
	end)
	frame.open:SetPoint("TOPRIGHT", -2, -2)
	frame:Hide()
	-- (the look switched: its rows in the new colours)
	Skin:OnLooks(function()
		if frame:IsShown() and Dock.inst then
			frame.view:SetInstance(Dock.inst, true)
		end
	end)
end

-- Beside the map's window: on its right, else its left, else over its left edge (a full-screen map).
function Dock:Place()
	local frame, map = self.frame, _G.WorldMapFrame
	frame:ClearAllPoints()
	frame:SetFrameLevel(math.min(map:GetFrameLevel() + 700, 9900))
	local scale = map:GetEffectiveScale()
	local left, right = map:GetLeft(), map:GetRight()
	local screen = UIParent:GetRight() * UIParent:GetEffectiveScale()
	local width = WIDTH * frame:GetEffectiveScale()
	if right and right * scale + width + 4 <= screen then
		frame:SetPoint("TOPLEFT", map, "TOPRIGHT", 2, 0)
		frame:SetPoint("BOTTOMLEFT", map, "BOTTOMRIGHT", 2, 0)
	elseif left and left * scale - width - 4 >= 0 then
		frame:SetPoint("TOPRIGHT", map, "TOPLEFT", -2, 0)
		frame:SetPoint("BOTTOMRIGHT", map, "BOTTOMLEFT", -2, 0)
	else
		-- (over OpenMap's dungeon view, which sits thousands of levels above the map's window)
		local view = _G.OpenMapDungeonView or map
		frame:SetFrameLevel(math.min(view:GetFrameLevel() + 300, 9900))
		frame:SetPoint("TOPLEFT", view, "TOPLEFT", 8, -40)
		frame:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", 8, 8)
	end
end

function Dock:Hide()
	if self.frame then
		self.frame:Hide()
	end
	self.inst = nil
end

-- OpenMap's dungeon panel fills its sections again (registering ours anew does that: its API.lua).
function Dock:RefreshSection()
	local OM = self.om
	if OM and type(OM.RegisterDungeonSection) == "function" then
		pcall(OM.RegisterDungeonSection, "dLootTable", Section)
	end
end

-- Shows the panel for what OpenMap shows now (the wing of the floor on its map), or hides it.
function Dock:Check()
	local shown, view = ShownInOpenMap()
	local inst
	if view and not self.hooked then
		-- (its arrows over the map: the wing changes at once, not at the next look)
		self.hooked = true
		local buttons = { rawget(view, "prev"), rawget(view, "next") }
		-- (and its panel's tabs: the Loot tab's list at once)
		local side = rawget(view, "side")
		local tabs = type(side) == "table" and rawget(side, "tabs")
		for _, button in ipairs(type(tabs) == "table" and tabs or {}) do
			buttons[#buttons + 1] = button
		end
		for _, button in ipairs(buttons) do
			if type(button) == "table" and type(button.HookScript) == "function" then
				pcall(button.HookScript, button, "OnClick", function()
					Dock:Check()
				end)
			end
		end
	end
	if shown then
		local same = shown == self.openMapInst
		if not same then
			self.openMapInst = shown
			self.matched = Match(tonumber(shown[1]), shown[2], tonumber(shown[4]), tonumber(shown[5]))
		end
		inst = WingOnFloor(self.matched, view)
		-- (another wing of the same dungeon, by its arrows: OpenMap's own panel only fills its
		-- section when it opens a dungeon, so it's told to fill it again)
		if same and inst ~= self.wing then
			self:RefreshSection()
		end
		self.wing = inst
		Embed:Check(view, inst)
		Pins:Update(view, inst)
	else
		self.openMapInst = nil
		self.closedFor = nil
		self.wing = nil
		inst = self.eventInst
		Embed:Hide()
		Pins:Hide()
	end
	if not inst or not ns.db.dock or (self.closedFor and (self.closedFor == inst or self.closedFor == shown)) then
		self:Hide()
		return
	end
	if not self.frame then
		self:Create()
	end
	if inst ~= self.inst or not self.frame:IsShown() then
		self.inst = inst
		self:Place()
		self.frame:Show()
		self.frame.view:SetInstance(inst)
	end
end

------------------------------------------------------------------------
-- The boss pins on OpenMap's dungeon map
------------------------------------------------------------------------

-- OpenMap pins bosses on its maps by the names its own data has (English, from the journals) and
-- draws a skull where it has no portrait. Ours go with its pins: a click opens that boss's loot in
-- our list (the panel beside the map, else OpenMap's own Loot tab), the tooltip names the boss in
-- the player's language with its best drops, and a skull becomes the boss's portrait. A boss it has
-- no place for (all of Scarlet Monastery's) gets a pin of ours where Data/Maps.lua has one. Its pins
-- are only hooked and their icon drawn on: never moved, and none of its own scripts replaced.

local PIN = 22

-- The boss a pin of OpenMap's is: by its name, English or the player's language, among the bosses
-- of the wing shown (a floor is one wing's: Data/Instances.lua's floors).
local function BossNamed(name, inst)
	if type(name) ~= "string" or not inst then
		return nil
	end
	local folded = Widgets.Fold(name)
	for _, boss in ipairs(inst.bosses) do
		if not boss.trash and not boss.shared then
			local english, game, localized = ns.BossAliases(boss)
			if english == name or Widgets.Fold(english) == folded or Widgets.Fold(ns.BossName(boss)) == folded
				or game and Widgets.Fold(game) == folded or localized and Widgets.Fold(localized) == folded then
				return boss
			end
		end
	end
end
Pins.BossNamed = BossNamed

-- Our list at the boss's loot: the panel beside the map, else OpenMap's Loot tab (brought up).
function Pins:Focus(boss, inst)
	local frame = Dock.frame and Dock.frame:IsShown() and Dock.frame
		or Embed.frame and Embed.frame:IsShown() and Embed.frame
	if not frame and ns.db.inOpenMap then
		local side = Embed.SidePanel(self.view)
		for _, tab in ipairs(type(side) == "table" and type(rawget(side, "tabs")) == "table" and side.tabs or {}) do
			if rawget(tab, "key") == "loot" and type(tab.Click) == "function" then
				pcall(tab.Click, tab)
				Dock:Check()
				break
			end
		end
		frame = Embed.frame and Embed.frame:IsShown() and Embed.frame
	end
	if not frame then
		return
	end
	if frame.view.inst ~= inst then
		frame.view:SetInstance(inst)
	end
	frame.view:FocusBoss(boss)
end

local function OpenMapPinEnter(pin)
	local boss = BossNamed(rawget(pin, "name"), Pins.inst)
	if boss then
		ns.MapView.BossTip(pin, boss, tonumber(rawget(pin, "index")))
	end
end

local function OpenMapPinClick(pin)
	local boss = BossNamed(rawget(pin, "name"), Pins.inst)
	if boss then
		Pins:Focus(boss, Pins.inst)
	end
end

local function OurPinEnter(pin)
	ns.MapView.BossTip(pin, pin.boss, pin.order)
end

local function OurPinClick(pin)
	Pins:Focus(pin.boss, pin.inst)
end

local function OurPin(page, n)
	local pin = Pins.ours[n]
	if not pin then
		pin = CreateFrame("Button", nil, page)
		pin:SetSize(PIN, PIN)
		pin.ring = pin:CreateTexture(nil, "BACKGROUND")
		pin.ring:SetPoint("CENTER")
		pin.ring:SetSize(PIN + 6, PIN + 6)
		pin.ring:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
		pin.ring:SetVertexColor(0, 0, 0, 0.7)
		pin.num = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		pin.num:SetPoint("CENTER", pin, "BOTTOMRIGHT", -2, 3)
		pin:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
		pin:SetScript("OnEnter", OurPinEnter)
		pin:SetScript("OnLeave", GameTooltip_Hide)
		pin:SetScript("OnClick", OurPinClick)
		Pins.ours[n] = pin
	elseif pin:GetParent() ~= page then
		pin:SetParent(page)
	end
	pin:SetFrameLevel(page:GetFrameLevel() + 5)
	return pin
end

-- (OpenMap's setting "Dungeon maps: bosses": off, no pins of ours either)
local function OpenMapShowsBosses()
	local saved = rawget(_G, "OpenMapDB")
	local db = type(saved) == "table" and type(saved.worldmap) == "table" and saved.worldmap
	return not db or db.dungeonBosses ~= false
end

function Pins:Hide()
	for _, pin in ipairs(self.ours) do
		pin:Hide()
	end
	self.inst, self.view = nil, nil
end

-- Our pins where they go on OpenMap's picture (its page: the picture at the size shown).
function Pins:Layout()
	local page = self.page
	if not page then
		return
	end
	local pw, ph = page:GetSize()
	if not pw or pw <= 0 or not ph or ph <= 0 then
		return
	end
	for _, pin in ipairs(self.ours) do
		if pin:IsShown() and pin.place then
			pin:ClearAllPoints()
			pin:SetPoint("CENTER", page, "TOPLEFT", pin.place[2] * pw, -pin.place[3] * ph)
		end
	end
end

-- OpenMap's view shows inst (our wing of the floor on its map): its pins hooked and drawn on, ours
-- for the bosses it pins none of.
function Pins:Update(view, inst)
	self.view, self.inst = view, inst
	local pinned = {}
	local theirs = rawget(view, "bossPins")
	for _, pin in ipairs(type(theirs) == "table" and theirs or {}) do
		if type(pin) == "table" and type(pin.IsShown) == "function" and pin:IsShown() then
			if not rawget(pin, "dltHooked") and type(pin.HookScript) == "function" then
				pin.dltHooked = true
				pcall(pin.HookScript, pin, "OnEnter", OpenMapPinEnter)
				pcall(pin.HookScript, pin, "OnClick", OpenMapPinClick)
			end
			local name = rawget(pin, "name")
			local boss = BossNamed(name, inst)
			if boss then
				pinned[boss] = true
				-- (a skull of OpenMap's: the boss's portrait, drawn again when the pin is another boss's
				-- or OpenMap has drawn its skull again)
				local icon = rawget(pin, "icon")
				if not rawget(pin, "displayID") and boss.look and type(icon) == "table"
					and (pin.dltName ~= name or icon:GetTexture() ~= pin.dltTexture) then
					pin.dltName = name
					if not Widgets.Portrait(icon, boss.look, function()
						return rawget(pin, "name") == name
					end) then
						icon:SetTexture(Widgets.SKULL)
					end
					pin.dltTexture = icon:GetTexture()
				end
			end
		end
	end
	local page = rawget(view, "page")
	local n = 0
	local floor = tonumber(rawget(view, "floor"))
	if type(page) == "table" and type(page.GetSize) == "function" and floor and inst and inst.map
		and rawget(view, "source") == "blizzard" and OpenMapShowsBosses() then
		if page ~= self.page then
			self.page = page
			pcall(page.HookScript, page, "OnSizeChanged", function()
				Pins:Layout()
			end)
		end
		local places = ns.BossPlaces[inst.map] or {}
		for order, boss in ipairs(inst.bosses) do
			local place = ns.BossPlace(places, boss)
			if place and place[1] == floor and not pinned[boss] then
				n = n + 1
				local pin = OurPin(page, n)
				pin.boss, pin.inst, pin.place, pin.order = boss, inst, place, order
				pin.num:SetText(order)
				Widgets.PinPortrait(pin, boss.look or place[4])
				pin:Show()
			end
		end
	end
	for k = n + 1, #self.ours do
		self.ours[k]:Hide()
	end
	self:Layout()
end

------------------------------------------------------------------------
-- The section on OpenMap's dungeon maps
------------------------------------------------------------------------

local function BestDrops(boss, count)
	local names = {}
	for i = 1, #boss.loot, 2 do
		local id = boss.loot[i]
		if ns.Quality(id) >= 3 then
			names[#names + 1] = ns.ItemText(id)
			if #names >= count then
				break
			end
		end
	end
	return names
end

function Section(info)
	local first = type(info) == "table" and type(info.instances) == "table" and info.instances[1]
	if type(first) ~= "table" then
		return nil
	end
	local shown, view = ShownInOpenMap()
	local inst
	if shown then
		inst = WingOnFloor(Match(tonumber(shown[1]), shown[2], tonumber(shown[4]), tonumber(shown[5])), view)
	else
		inst = Match(nil, first.name, first.minLevel, first.maxLevel)
	end
	if not inst then
		return nil
	end
	local lines = {}
	for _, boss in ipairs(inst.bosses) do
		if not boss.trash and not boss.shared and #lines < 38 then
			local drops = BestDrops(boss, 2)
			if #drops > 0 then
				lines[#lines + 1] = ("|cffffffff%s|r: %s"):format(ns.BossName(boss), table.concat(drops, ", "))
			end
		end
	end
	if #lines == 0 then
		return nil
	end
	lines[#lines + 1] = "|cff998866" .. (ns.db.inOpenMap and L["The whole table: the Loot tab"]
		or ns.db.dock and L["The whole table: the panel beside the map"] or L["The whole table: /dlt"]) .. "|r"
	return "dLootTable", lines
end

------------------------------------------------------------------------
-- Hooking up
------------------------------------------------------------------------

local ticker

local function StartWatching()
	if ticker then
		return
	end
	Dock:Check()
	ticker = C_Timer.NewTicker(TICK, function()
		Dock:Check()
	end)
end

local function StopWatching()
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
	Dock:Hide()
	Embed:Hide()
	Dock.closedFor = nil
end

local function Register(OM)
	pcall(OM.RegisterMenuToggle, "dLootTable", {
		id = "browser",
		label = "dLootTable",
		get = function()
			return ns.Browser and ns.Browser:IsShown() or false
		end,
		set = function()
			ns.Toggle()
			if OM.RefreshMenuToggles then
				pcall(OM.RefreshMenuToggles)
			end
		end,
		icon = "Interface\\Icons\\INV_Misc_Book_11",
		tab = "more",
		section = "dLootTable",
		onRightClick = function()
			ns.SetFlag("dock", L["Loot beside OpenMap's dungeon maps"])
		end,
		rightClickTip = L["loot beside dungeon maps on or off"],
		-- (lit while the panel beside dungeon maps is on, the right-click's switch; never grey)
		lit = function()
			return ns.db.dock and true or false
		end,
		grey = false,
	})
	pcall(OM.RegisterMenuToggle, "dLootTable", {
		id = "dock",
		label = L["Loot beside dungeon maps"],
		get = function()
			return ns.db.dock
		end,
		set = function(on)
			ns.db.dock = on and true or false
			ns.Fire("Settings")
		end,
		icon = "Interface\\Icons\\INV_Misc_Coin_02",
		tab = "show",
		section = "dLootTable",
	})
	Dock.om = OM
	pcall(OM.RegisterDungeonSection, "dLootTable", Section)
	if OM.RegisterCallback then
		-- (the game's own dungeon maps, on clients that have them)
		pcall(OM.RegisterCallback, Dock, "OpenMap_DungeonMapShown", function(_, info)
			local first = type(info) == "table" and type(info.instances) == "table" and info.instances[1]
			Dock.eventInst = type(first) == "table" and Match(nil, first.name, first.minLevel, first.maxLevel) or nil
			Dock:Check()
		end)
		pcall(OM.RegisterCallback, Dock, "OpenMap_DungeonMapHidden", function()
			Dock.eventInst = nil
			Dock:Check()
		end)
	end
end

-- OpenMap is there, with the API we know (its settings in our Settings tab only then).
function ns.HasOpenMapAPI()
	local OM = rawget(_G, "OpenMapAPI")
	return type(OM) == "table" and OM.major == 1
end

ns.On("Login", function()
	local map = _G.WorldMapFrame
	local OM = _G.OpenMapAPI
	if not ns.HasOpenMapAPI() or not map then
		return
	end
	Register(OM)
	map:HookScript("OnShow", StartWatching)
	map:HookScript("OnHide", StopWatching)
	if map:IsShown() then
		StartWatching()
	end
	ns.On("Settings", function()
		if map:IsShown() then
			Dock:Check()
		end
		if OM.RefreshMenuToggles then
			pcall(OM.RefreshMenuToggles)
		end
	end)
	ns.On("BrowserShown", function()
		if OM.RefreshMenuToggles then
			pcall(OM.RefreshMenuToggles)
		end
	end)
end)
