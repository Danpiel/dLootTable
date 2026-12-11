-- OpenMap (docs/api.md in its repository): dLootTable's buttons in its menu and on its tray, a section
-- on its dungeon maps (each boss's best drops, in its Bosses tab), and a panel beside its dungeon
-- map with the dungeon's whole loot table and quests.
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
-- The panel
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
		for _, key in ipairs({ "prev", "next" }) do
			local button = rawget(view, key)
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
	else
		self.openMapInst = nil
		self.closedFor = nil
		self.wing = nil
		inst = self.eventInst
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
	lines[#lines + 1] = "|cff998866" .. (ns.db.dock and L["The whole table: the panel beside the map"] or L["The whole table: /dlt"]) .. "|r"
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

ns.On("Login", function()
	local map = _G.WorldMapFrame
	local OM = _G.OpenMapAPI
	if type(OM) ~= "table" or OM.major ~= 1 or not map then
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
