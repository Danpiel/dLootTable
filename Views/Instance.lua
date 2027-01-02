-- A dungeon or raid: its loot by boss, its quests with their chains, and its map. The browser shows
-- it in full, as AtlasLoot and NeedRoll do: its bosses in a column on the left ("All loot" first),
-- the one chosen's loot on the right in a grid, sorted into quest items, weapons, armour,
-- accessories, recipes and the rest. The panel beside OpenMap's dungeon map shows it compact (loot
-- and quests: the map is OpenMap's own there), and OpenMap's own panel bare (the loot alone); both
-- narrow, the bosses' loot under their names, folding.

local _, ns = ...
local L = ns.L
local Skin = ns.Skin
local Widgets = ns.Widgets
local Views = ns.Views

local InstanceView = {}
ns.InstanceView = InstanceView

local Methods = {}

local BOSS_W = 190
local TOP = 72
local GOLD = { 1, 0.82, 0 }
local GREY = { 0.6, 0.6, 0.6 }

-- (the boss column's first entry: every boss's loot at once)
local ALL = { all = true }

local ALL_ICON = "Interface\\Icons\\INV_Box_01"
local TRASH_ICON = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01"
local SHARED_ICON = "Interface\\Icons\\INV_Misc_Bag_10"
local CHEST_ICON = "Interface\\Icons\\INV_Box_02"

-- A boss's picture on its entry: its portrait (a skull where the game draws none); the trash's, the
-- shared loot's and a chest's (Dire Maul's tribute) an icon of their own.
local function BossIcon(entry, boss)
	if boss.trash then
		entry.icon = TRASH_ICON
	elseif boss.shared then
		entry.icon = SHARED_ICON
	elseif boss.chest then
		entry.icon = CHEST_ICON
	else
		entry.portrait, entry.icon = boss.look, Widgets.SKULL
	end
	return entry
end

local function FoldKey(inst, boss)
	return inst.map .. ":" .. (boss.gameName or boss.name or "?")
end

local function Folded(inst, boss)
	local folded = ns.db.collapsed[FoldKey(inst, boss)]
	if folded == nil then
		folded = (boss.trash or boss.shared) and true or false
	end
	return folded
end

-- (a header folds only when it has rows: nil, else true / false)
local function FoldState(folds, folded)
	if folds then
		return folded and true or false
	end
	return nil
end

-- Where a boss's chances come from, in a line.
local function BossNote(boss)
	if boss.rare then
		return L["A rare creature in this dungeon"], GREY
	elseif boss.trash then
		return L["Items only this dungeon's other creatures drop"], GREY
	elseif boss.shared then
		return L["Items several of this dungeon's bosses can drop, or its bosses and other creatures"], GREY
	elseif boss.inShared and #boss.loot == 0 then
		return L["All its loot is in the Shared loot."], GREY
	elseif boss.seen and boss.seen > 0 then
		return L["Chances seen over %d loot windows in WoW Forever"]:format(boss.seen), { 0.5, 0.9, 0.5 }
	elseif boss.ownSeen then
		return L["Loot from your own loot windows: %d"]:format(boss.ownSeen), { 0.5, 0.8, 1 }
	elseif #boss.loot > 0 then
		return L["No WoW Forever loot seen yet: the classic loot table's chances (~)"], { 0.7, 0.7, 0.7 }
	end
	return L["No loot seen yet: what you loot from it shows here."], { 0.7, 0.7, 0.7 }
end

-- No fixed point on these dungeon floors. Show the search area in the list.
local T = ns.DanpielUI.Text
local searchArea = {
	[6231] = T("Outside the instance, near the teleporter.", "Снаружи подземелья, у телепорта.",
		"Außerhalb der Instanz beim Teleporter.", "Hors de l’instance, près du téléporteur."),
	[255699] = T("Rare patrol in the western part of the ruins.", "Редкий патруль в западной части руин.",
		"Seltene Patrouille im Westen der Ruinen.", "Patrouille rare à l’ouest des ruines."),
	[261993] = T("Look near the gorillas in Eastgrotto.", "Ищите у горилл в восточном гроте.",
		"Bei den Gorillas in der Ostgrotte suchen.", "Cherchez près des gorilles dans la grotte est."),
}

local function BossEnter(entry, row)
	local boss, inst = entry.boss, entry.inst
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:AddLine(ns.BossName(boss), 1, 0.82, 0)
	local area = boss.npc and searchArea[boss.npc[1]]
	if area then GameTooltip:AddLine(area, 0.6, 0.85, 1, true) end
	local note, color = BossNote(boss)
	if boss.rare and boss.seen and boss.seen > 0 then
		GameTooltip:AddLine(note, color[1], color[2], color[3], true)
		note, color = L["Chances seen over %d loot windows in WoW Forever"]:format(boss.seen), { 0.5, 0.9, 0.5 }
	end
	GameTooltip:AddLine(note, color[1], color[2], color[3], true)
	if not entry.compact and ns.MapView.HasPlace(inst, boss) then
		GameTooltip:AddLine(L["Right-click: show it on the map"], 0.5, 0.5, 0.5)
	end
	GameTooltip:Show()
end

-- How many of a boss's items the quality filter shows.
local function Count(boss, seen)
	local count = 0
	for i = 1, #boss.loot, 2 do
		local id = boss.loot[i]
		if (not seen or not seen[id]) and Views.ItemShown(id, "") then
			count = count + 1
			if seen then
				seen[id] = true
			end
		end
	end
	return count
end

-- compact: the panel beside OpenMap's map (no Map tab); bare: inside OpenMap's own panel, under
-- its title and tabs: the loot list alone.
function InstanceView:Create(parent, compact, bare)
	local view = CreateFrame("Frame", nil, parent)
	Mixin(view, Methods)
	view.compact = compact or bare
	view.bare = bare
	compact = view.compact
	view.filter = ""
	view.openQuests = {}
	view.chosen = {}
	view.focused = {}

	view.title = view:CreateFontString(nil, "OVERLAY", compact and "GameFontNormal" or "GameFontNormalLarge")
	view.title:SetPoint("TOPLEFT", 6, -6)
	view.title:SetPoint("TOPRIGHT", compact and -110 or -90, -6)
	view.title:SetJustifyH("LEFT")
	view.title:SetWordWrap(false)
	Skin:Font(view.title)
	view.info = view:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	view.info:SetPoint("TOPLEFT", view.title, "BOTTOMLEFT", 0, -4)
	view.info:SetPoint("TOPRIGHT", view.title, "BOTTOMRIGHT", compact and 104 or 0, -4)
	view.info:SetJustifyH("LEFT")
	view.info:SetWordWrap(false)
	Skin:Font(view.info)

	local defs = { { "loot", L["Loot"] }, { "quests", L["Quests"] } }
	if not compact then
		defs[3] = { "map", L["Map"] }
	end
	view.tabs = Widgets.Tabs(view, defs, function(key)
		view:SetTab(key)
	end)
	-- (on their bottom edge, just above the list: the game's tabs are taller than the flat ones)
	view.tabs[1]:SetPoint("BOTTOMLEFT", view, "TOPLEFT", 4, -(TOP - 2))

	if not compact then
		-- the bosses, a column left of the loot, a thin line between
		view.bosses = Widgets.List(view)
		view.bosses:SetPoint("TOPLEFT", 0, -TOP)
		view.bosses:SetPoint("BOTTOMRIGHT", view, "BOTTOMLEFT", BOSS_W, 2)
		view.divider = view:CreateTexture(nil, "ARTWORK")
		view.divider:SetColorTexture(1, 1, 1, 0.08)
		view.divider:SetWidth(1)
		view.divider:SetPoint("TOPLEFT", BOSS_W + Widgets.BAR_ROOM + 3, -TOP)
		view.divider:SetPoint("BOTTOMLEFT", BOSS_W + Widgets.BAR_ROOM + 3, 2)
	end

	view.list = Widgets.List(view)
	if not compact then ns.Browser:LootControls(view) end

	if not compact then
		view.map = ns.MapView:Create(view)
		view.map:SetPoint("TOPLEFT", 0, -TOP)
		view.map:SetPoint("BOTTOMRIGHT", 0, 2)
		view.map:Hide()
	end

	if bare then
		view.title:Hide()
		view.info:Hide()
		for _, tab in ipairs(view.tabs) do
			tab:Hide()
		end
	end

	ns.On("Changed", function()
		if view:IsVisible() and view.inst then
			view:Refresh(true)
		end
	end)
	view:SetTab(bare and "loot" or compact and ns.db.dockTab or ns.db.instanceTab)
	return view
end

function Methods:SetInstance(inst, keepScroll)
	if self.inst ~= inst then
		self.openQuests = {}
		keepScroll = false
	end
	self.inst = inst
	self.title:SetText(ns.InstanceName(inst))
	local parts = {}
	if inst.world then
		parts[#parts + 1] = L["The open world's raid bosses"]
	else
		if inst.min and inst.max and inst.max > 0 then
			parts[#parts + 1] = inst.min == inst.max and L["Level %d"]:format(inst.max) or L["Levels %d–%d"]:format(inst.min, inst.max)
		end
		local sizes = {}
		for _, size in ipairs(inst.sizes or {}) do
			sizes[#sizes + 1] = tostring(size)
		end
		if #sizes > 0 then
			parts[#parts + 1] = L["%s players"]:format(table.concat(sizes, "/"))
		end
		parts[#parts + 1] = inst.raid and L["Raid"] or L["Dungeon"]
	end
	self.info:SetText(table.concat(parts, "  /  "))
	if self.map then
		self.map:SetInstance(inst, function(boss)
			self:FocusBoss(boss)
		end)
	end
	self:Refresh(keepScroll)
end

-- The list where it goes for the tab: right of the bosses on the Loot tab, else all the width.
function Methods:PlaceList()
	local list = self.list
	list:ClearAllPoints()
	if self.bare then
		list:SetPoint("TOPLEFT", 0, 0)
		list:SetPoint("BOTTOMRIGHT", -Widgets.BAR_ROOM, 0)
		return
	end
	local beside = self.bosses and self.tab == "loot"
	list:SetPoint("TOPLEFT", beside and (BOSS_W + Widgets.BAR_ROOM + 8) or 0, -TOP)
	list:SetPoint("BOTTOMRIGHT", -Widgets.BAR_ROOM, 2)
	if self.bosses then
		self.bosses:SetShown(beside)
		self.divider:SetShown(beside)
	end
end

function Methods:SetTab(key)
	if key == "map" and not self.map then
		key = "loot"
	end
	if key ~= "loot" and key ~= "quests" and key ~= "map" then
		key = "loot"
	end
	self.tab = key
	if self.controls then self.controls:SetShown(key == "loot") end
	if self.bare then
		-- (no tab of its own to remember: OpenMap's panel chose it)
	elseif self.compact then
		ns.db.dockTab = key
	else
		ns.db.instanceTab = key
	end
	self.tabs.Select(key)
	self:PlaceList()
	self.list:SetShown(key ~= "map")
	if key == "map" and self.bosses then
		self.bosses:SetShown(false)
		self.divider:SetShown(false)
	end
	if self.map then
		self.map:SetShown(key == "map")
	end
	self:Refresh(false, true)
end

function Methods:SetFilter(text)
	self.filter = text or ""
	self:Refresh()
end

-- The boss whose loot the full view shows (ALL: every boss's): the one chosen in this dungeon, else
-- its first boss.
function Methods:Chosen()
	local inst = self.inst
	local chosen = self.chosen[inst]
	if chosen == ALL then
		return ALL
	end
	for _, boss in ipairs(inst.bosses) do
		if boss == chosen then
			return boss
		end
	end
	for _, boss in ipairs(inst.bosses) do
		if not boss.trash and not boss.shared then
			return boss
		end
	end
	return inst.bosses[1] or ALL
end

-- (another boss's loot fades in where the one before's was; its row in the column lights up)
function Methods:Choose(boss)
	if not self.compact and self:Chosen() ~= boss then ns.Browser:Remember() end
	local another = self:Chosen() ~= boss
	self.chosen[self.inst] = boss
	self:Refresh(false, true)
	if another and self.tab == "loot" then
		self.list:FadeIn()
	end
end

-- Opens a boss's loot (a boss picked on the map, a link): chosen in the full view, its row lit up in
-- the boss column; unfolded at the top in the narrow ones, its name lit (until another boss is
-- picked) and a light over it and its loot that draws the eye there.
function Methods:FocusBoss(boss)
	if not self.compact then
		local another = self:Chosen() ~= boss
		self.chosen[self.inst] = boss
		if self.tab ~= "loot" then
			self:SetTab("loot")
		else
			self:Refresh(false, true)
			if another then
				self.list:FadeIn()
			end
		end
		local function Row(entry)
			return entry.boss == boss
		end
		self.bosses:ScrollTo(Row, function()
			self.bosses:Flash(Row)
		end)
		return
	end
	self.focused[self.inst] = boss
	ns.db.collapsed[FoldKey(self.inst, boss)] = false
	if self.tab ~= "loot" then
		self:SetTab("loot")
	else
		self:Refresh(true)
	end
	local function Header(entry)
		return entry.kind == "header" and entry.boss == boss
	end
	self.list:ScrollTo(Header, function()
		self.list:Flash(Header, true)
	end)
end

-- The boss column: "All loot", then each boss with how many items it shows.
function Methods:BossEntries()
	local inst = self.inst
	local chosen = self:Chosen()
	local seen = {}
	local total = 0
	for _, boss in ipairs(inst.bosses) do
		total = total + Count(boss, seen)
	end
	local entries = {
		{
			text = L["All loot"],
			icon = ALL_ICON,
			textColor = GOLD,
			right = total > 0 and tostring(total) or nil,
			selected = chosen == ALL,
			onClick = function()
				self:Choose(ALL)
			end,
		},
	}
	for _, boss in ipairs(inst.bosses) do
		local count = Count(boss)
		local name = ns.BossName(boss)
		if boss.rare then
			name = name .. "  |cff9d9d9d" .. L["rare"] .. "|r"
		end
		entries[#entries + 1] = BossIcon({
			boss = boss,
			inst = inst,
			text = name,
			textColor = (boss.trash or boss.shared or count == 0) and GREY or nil,
			right = count > 0 and tostring(count) or nil,
			selected = chosen == boss,
			onEnter = BossEnter,
			onClick = function(entry, button)
				if button == "RightButton" and self.map then
					self:SetTab("map")
					self.map:ShowBoss(entry.boss)
					return
				end
				self:Choose(entry.boss)
			end,
		}, boss)
	end
	for _, entry in ipairs(entries) do entry.height = 36 end
	return entries
end

-- The full view's loot: the chosen boss's (or every boss's), sorted into groups, in a grid.
function Methods:GridEntries()
	local inst, filter = self.inst, self.filter
	local chosen = self:Chosen()
	local entries, items = {}, {}
	local any = false
	if chosen == ALL then
		entries[1] = { text = L["All loot"], icon = ALL_ICON, textColor = GOLD, font = "GameFontNormalLarge", sub = ns.InstanceName(inst), height = 40 }
		local seen = {}
		for _, boss in ipairs(inst.bosses) do
			for i = 1, #boss.loot, 2 do
				local id = boss.loot[i]
				any = true
				if not seen[id] and Views.ItemShown(id, filter) then
					seen[id] = true
					items[#items + 1] = { id, boss.loot[i + 1], {
						sub2 = ns.BossName(boss),
						seen = boss.seen,
						own = boss.own and boss.own[id] and boss.ownSeen or nil,
					} }
				end
			end
		end
	else
		local boss = chosen
		local note, color = BossNote(boss)
		entries[1] = BossIcon({
			boss = boss,
			inst = inst,
			text = ns.BossName(boss),
			textColor = GOLD,
			font = "GameFontNormalLarge",
			sub = "|cff" .. ("%02x%02x%02x"):format(color[1] * 255, color[2] * 255, color[3] * 255) .. note .. "|r",
			height = 40,
			onEnter = BossEnter,
			onClick = function(entry, button)
				if button == "RightButton" and self.map then
					self:SetTab("map")
					self.map:ShowBoss(entry.boss)
				end
			end,
		}, boss)
		for i = 1, #boss.loot, 2 do
			local id = boss.loot[i]
			any = true
			if id == self.revealItem or Views.ItemShown(id, filter) then
				items[#items + 1] = { id, boss.loot[i + 1], {
					seen = boss.seen,
					own = boss.own and boss.own[id] and boss.ownSeen or nil,
				} }
			end
		end
	end
	items = ns.Browser:FilterLoot(self, items)
	if #items == 0 then
		local none = chosen ~= ALL and chosen.inShared and L["All its loot is in the Shared loot."] or L["No loot seen yet."]
		entries[#entries + 1] = { kind = "text", font = "GameFontDisable", text = any and L["Nothing here matches."] or none }
		return entries
	end
	return ns.Browser:LootRows(self, items, entries)
end

-- The narrow views' loot: each boss's under its name, folding.
function Methods:FoldedEntries()
	local inst, filter = self.inst, self.filter
	local entries = {}
	local refresh = function()
		self:Refresh(true)
	end
	for _, boss in ipairs(inst.bosses) do
		local items = {}
		local bossMatches = filter ~= "" and Widgets.Matches(filter, ns.BossName(boss), ns.BossAliases(boss))
		for i = 1, #boss.loot, 2 do
			local id = boss.loot[i]
			if Views.ItemShown(id, bossMatches and "" or filter) then
				items[#items + 1] = i
			end
		end
		local unfiltered = filter == "" and (ns.db.minQuality or 0) <= 1
		if #items > 0 or unfiltered then
			local folded = Folded(inst, boss)
			if filter ~= "" then
				folded = false
			end
			local name = ns.BossName(boss)
			if boss.rare then
				name = name .. "  |cff9d9d9d" .. L["rare"] .. "|r"
			end
			entries[#entries + 1] = BossIcon({
				kind = "header",
				boss = boss,
				inst = inst,
				compact = self.compact,
				text = name,
				right = #items > 0 and tostring(#items) or nil,
				folded = FoldState(#items > 0, folded),
				selected = self.focused[inst] == boss or nil,
				onEnter = BossEnter,
				onClick = function(entry)
					local key = FoldKey(inst, entry.boss)
					ns.db.collapsed[key] = not Folded(inst, entry.boss)
					refresh()
				end,
			}, boss)
			if #items == 0 then
				local none = boss.inShared and #boss.loot == 0 and L["All its loot is in the Shared loot."] or L["No loot seen yet."]
				entries[#entries + 1] = { kind = "text", text = none, font = "GameFontDisable", indent = 1 }
			elseif not folded then
				local loot = {}
				for _, i in ipairs(items) do
					local id = boss.loot[i]
					loot[#loot + 1] = Views.ItemEntry(id, boss.loot[i + 1], {
						compact = true,
						seen = boss.seen,
						own = boss.own and boss.own[id] and boss.ownSeen or nil,
					})
				end
				-- (the window's grouping: the boss's loot in its groups, their names as small lines)
				for _, entry in ipairs(Views.Regroup(loot, nil, true)) do
					entries[#entries + 1] = entry
				end
			end
		end
	end
	if #entries == 0 then
		entries[1] = { kind = "text", text = L["Nothing here matches."], font = "GameFontDisable" }
	end
	return entries
end

function Methods:LootEntries()
	if self.compact then
		return self:FoldedEntries()
	end
	return self:GridEntries()
end

function Methods:QuestEntries()
	local entries, count = Views.QuestEntries(self.inst.quests or {}, self.openQuests, self.filter, function()
		self:Refresh(true)
	end, nil, self.compact)
	if count == 0 then
		entries[#entries + 1] = {
			kind = "text",
			font = "GameFontDisable",
			text = (#(self.inst.quests or {}) == 0) and L["No quests known for it."] or L["No quests here for your character (the settings can show the other side's and classes')."],
		}
	end
	return entries
end

-- Draws the tab again; keepScroll: the list where it was (a refresh of the same thing),
-- keepBosses: the boss column where it was (another boss chosen, another tab).
function Methods:Refresh(keepScroll, keepBosses)
	if not self.inst then
		return
	end
	if self.tab == "map" then
		return
	end
	if self.tab == "loot" and self.bosses then
		self.bosses:SetEntries(self:BossEntries(), keepScroll or keepBosses)
	end
	local entries = self.tab == "quests" and self:QuestEntries() or self:LootEntries()
	self.list:SetEntries(entries, keepScroll)
end
