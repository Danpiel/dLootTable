-- A dungeon's map: Blizzard's own pictures of its floors (each 4 x 3 tiles of 256, the picture the
-- top left 1002 x 668 of them; Data/Maps.lua, from OpenMap's data) with the bosses on them. A boss's
-- pin shows its portrait and, under it, its name; a click on it opens its loot. WoW Forever's own dungeons, which the game
-- has no map of: the maps OpenMap ships (drawn by a player, or built from the minimap's pictures),
-- shown from its folder when it's installed, with who drew them.

local _, ns = ...
local L = ns.L
local Skin = ns.Skin
local Widgets = ns.Widgets

local MapView = {}
ns.MapView = MapView

local PIC_W, PIC_H = 1002, 668
local BAR_H = 26
local PIN = 30

local Methods = {}

-- OpenMap's folder is there (its textures are files on disk: they show whether it's on or not)
local function HasOpenMap()
	local addons = C_AddOns
	if addons and addons.DoesAddOnExist then
		local ok, there = pcall(addons.DoesAddOnExist, "OpenMap")
		return ok and there and true or false
	end
	local info = (addons and addons.GetAddOnInfo) or _G.GetAddOnInfo
	if not info then
		return false
	end
	local ok, name, _, _, _, reason = pcall(info, "OpenMap")
	return ok and name ~= nil and reason ~= "MISSING"
end
MapView.HasOpenMap = HasOpenMap

-- A boss's tooltip on a map: its name in the player's language, its best drops, what a click does.
-- (number: its number on the map)
function MapView.BossTip(owner, boss, number)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	local name = ns.BossName(boss)
	GameTooltip:AddLine(number and ("%d. %s"):format(number, name) or name, 1, 0.82, 0)
	local shown = 0
	for i = 1, #boss.loot, 2 do
		local id = boss.loot[i]
		if ns.Quality(id) >= 3 then
			GameTooltip:AddDoubleLine(ns.ItemText(id), ns.ChanceText(boss.loot[i + 1]) or "", 1, 1, 1, 0.7, 0.7, 0.7)
			shown = shown + 1
			if shown >= 8 then
				break
			end
		end
	end
	GameTooltip:AddLine(L["Click: its loot"], 0.5, 0.5, 0.5)
	GameTooltip:Show()
end

local function PinEnter(pin)
	MapView.BossTip(pin, pin.boss)
end

local function PinClick(pin)
	local view = pin.view
	if view.onBoss then
		view.onBoss(pin.boss)
	end
end

local function CreatePin(view)
	local pin = CreateFrame("Button", nil, view.page)
	pin:SetSize(PIN, PIN)
	pin.ring = pin:CreateTexture(nil, "BACKGROUND")
	pin.ring:SetPoint("CENTER")
	pin.ring:SetSize(PIN + 4, PIN + 4)
	pin.ring:SetTexture("Interface\\Buttons\\WHITE8X8")
	pin.ring:SetVertexColor(0, 0, 0, 0.85)
	pin.portrait = pin:CreateTexture(nil, "ARTWORK")
	pin.portrait:SetAllPoints()
	if pin.portrait.SetMask then
		pcall(pin.portrait.SetMask, pin.portrait, "Interface\\CharacterFrame\\TempPortraitAlphaMask")
	end
	if pin.ring.SetMask then
		pcall(pin.ring.SetMask, pin.ring, "Interface\\CharacterFrame\\TempPortraitAlphaMask")
	end
	pin.number = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	pin.number:SetPoint("BOTTOMRIGHT", 4, -2)
	Skin:Font(pin.number)
	pin.label = pin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	pin.label:SetPoint("TOP", pin, "BOTTOM", 0, -2)
	pin.label:SetShadowOffset(1, -1)
	pin.label:SetShadowColor(0, 0, 0, 1)
	Skin:Font(pin.label)
	pin:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
	pin:SetScript("OnEnter", PinEnter)
	pin:SetScript("OnLeave", GameTooltip_Hide)
	pin:SetScript("OnClick", PinClick)
	pin.view = view
	return pin
end

function MapView:Create(parent)
	local view = CreateFrame("Frame", nil, parent)
	Mixin(view, Methods)
	view:SetClipsChildren(true)
	view.page = CreateFrame("Frame", nil, view)
	view.tiles = {}
	for i = 1, 12 do
		view.tiles[i] = view.page:CreateTexture(nil, "ARTWORK")
	end
	view.pins = {}
	view.prev = CreateFrame("Button", nil, view, "UIPanelButtonTemplate")
	view.prev:SetSize(26, 22)
	view.prev:SetText("<")
	view.prev:SetPoint("TOPLEFT", 4, -2)
	view.prev:SetScript("OnClick", function()
		view:ShowFloor(view.index - 1)
	end)
	view.next = CreateFrame("Button", nil, view, "UIPanelButtonTemplate")
	view.next:SetSize(26, 22)
	view.next:SetText(">")
	view.next:SetPoint("LEFT", view.prev, "RIGHT", 2, 0)
	view.next:SetScript("OnClick", function()
		view:ShowFloor(view.index + 1)
	end)
	Skin:Apply("Button", view.prev)
	Skin:Apply("Button", view.next)
	view.floorName = view:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	-- (both ends on the buttons' middle line: 2 down, half of their 22)
	view.floorName:SetPoint("LEFT", view.next, "RIGHT", 8, 0)
	view.floorName:SetPoint("RIGHT", view, "TOPRIGHT", -6, -13)
	view.floorName:SetJustifyH("LEFT")
	Skin:Font(view.floorName)
	view.empty = view:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	view.empty:SetPoint("CENTER")
	view.empty:SetWidth(320)
	view.empty:SetText(L["The game has no map of this dungeon."])
	Skin:Font(view.empty)
	view.credit = view:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	view.credit:SetPoint("BOTTOMRIGHT", -6, 4)
	view.credit:SetJustifyH("RIGHT")
	Skin:Font(view.credit)
	view:SetScript("OnSizeChanged", function()
		view:LayoutPage()
	end)
	return view
end

-- inst: an entry of ns.Instances; onBoss(boss) when a boss's pin is clicked.
function Methods:SetInstance(inst, onBoss)
	self.inst = inst
	self.onBoss = onBoss
	self.floors = {}
	local all = ns.DungeonMaps[inst.map]
	local openmap, missing = HasOpenMap(), false
	if all then
		for _, index in ipairs(inst.floors or {}) do
			local floor = all[index]
			if floor and floor.openmap and not openmap then
				missing = true
			elseif floor then
				self.floors[#self.floors + 1] = index
			end
		end
	end
	self.empty:SetText(missing and L["The game has no map of this dungeon. OpenMap has one: install it to see it here."]
		or L["The game has no map of this dungeon."])
	-- (the floor with the most of its bosses first)
	local places = ns.BossPlaces[inst.map] or {}
	local count = {}
	for _, boss in ipairs(inst.bosses) do
		local place = places[boss.name]
		if place then
			count[place[1]] = (count[place[1]] or 0) + 1
		end
	end
	local best = 1
	for i, index in ipairs(self.floors) do
		if (count[index] or 0) > (count[self.floors[best]] or 0) then
			best = i
		end
	end
	self:ShowFloor(best)
end

function Methods:ShowFloor(i)
	local floors = self.floors
	local has = #floors > 0
	self.empty:SetShown(not has)
	self.page:SetShown(has)
	self.prev:SetShown(#floors > 1)
	self.next:SetShown(#floors > 1)
	if not has then
		self.floorName:SetText("")
		self.credit:SetText("")
		for _, pin in ipairs(self.pins) do
			pin:Hide()
		end
		return
	end
	self.index = ((i - 1) % #floors) + 1
	local floorIndex = floors[self.index]
	local floor = ns.DungeonMaps[self.inst.map][floorIndex]
	for k, tile in ipairs(self.tiles) do
		tile:SetTexture(floor.tiles[k], nil, nil, "TRILINEAR")
	end
	self.credit:SetText(floor.openmap and (floor.credit and L["Map by %s, from OpenMap"]:format(floor.credit)
		or L["Map from OpenMap"]) or "")
	local name = floor.name or ns.InstanceName(self.inst)
	self.floorName:SetText(#floors > 1 and ("%s  |cff998866%d / %d|r"):format(name, self.index, #floors) or name)
	-- the pins
	local places = ns.BossPlaces[self.inst.map] or {}
	local n = 0
	for order, boss in ipairs(self.inst.bosses) do
		local place = places[boss.name]
		if place and place[1] == floorIndex then
			n = n + 1
			local pin = self.pins[n] or CreatePin(self)
			self.pins[n] = pin
			pin.boss = boss
			pin.place = place
			pin.number:SetText(order)
			pin.label:SetText(ns.BossName(boss))
			if not Widgets.Portrait(pin.portrait, boss.look or place[4]) then
				pin.portrait:SetTexture(Widgets.SKULL)
			end
			pin:Show()
		end
	end
	for k = n + 1, #self.pins do
		self.pins[k]:Hide()
	end
	self.shownPins = n
	self:LayoutPage()
end

function Methods:LayoutPage()
	if not self.index or #(self.floors or {}) == 0 then
		return
	end
	local w, h = self:GetWidth(), self:GetHeight() - BAR_H
	if not w or w <= 0 or not h or h <= 0 then
		return
	end
	local s = math.min(w / PIC_W, h / PIC_H)
	local pw, ph = PIC_W * s, PIC_H * s
	self.page:SetSize(pw, ph)
	self.page:ClearAllPoints()
	self.page:SetPoint("TOP", self, "TOP", 0, -BAR_H)
	for i, tile in ipairs(self.tiles) do
		local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
		local tw, th = math.min(256, PIC_W - col * 256), math.min(256, PIC_H - row * 256)
		tile:SetSize(tw * s, th * s)
		tile:ClearAllPoints()
		tile:SetPoint("TOPLEFT", self.page, "TOPLEFT", col * 256 * s, -row * 256 * s)
		tile:SetTexCoord(0, tw / 256, 0, th / 256)
	end
	for k = 1, self.shownPins or 0 do
		local pin = self.pins[k]
		pin:ClearAllPoints()
		pin:SetPoint("CENTER", self.page, "TOPLEFT", pin.place[2] * pw, -pin.place[3] * ph)
	end
end
