-- A dungeon or raid: its loot by boss, its quests with their chains, and its map. The browser shows
-- it in full; the panel beside OpenMap's dungeon map shows it compact (loot and quests: the map is
-- OpenMap's own there).

local _, ns = ...
local L = ns.L
local Skin = ns.Skin
local Widgets = ns.Widgets
local Views = ns.Views

local InstanceView = {}
ns.InstanceView = InstanceView

local Methods = {}

local function FoldKey(inst, boss)
	return inst.map .. ":" .. (boss.name or "?")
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

local function BossEnter(entry, row)
	local boss, inst = entry.boss, entry.inst
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:AddLine(ns.BossName(boss), 1, 0.82, 0)
	if boss.rare then
		GameTooltip:AddLine(L["A rare creature in this dungeon"], 0.8, 0.8, 0.8)
	elseif boss.trash then
		GameTooltip:AddLine(L["Items only this dungeon's other creatures drop"], 0.8, 0.8, 0.8, true)
	elseif boss.shared then
		GameTooltip:AddLine(L["Items most of this dungeon's bosses can drop"], 0.8, 0.8, 0.8, true)
	end
	if boss.seen and boss.seen > 0 then
		GameTooltip:AddLine(L["Chances seen over %d loot windows in WoW Forever"]:format(boss.seen), 0.5, 0.9, 0.5, true)
	elseif not boss.trash and not boss.shared then
		GameTooltip:AddLine(L["No WoW Forever loot seen yet: the classic loot table's chances (~)"], 0.7, 0.7, 0.7, true)
	end
	local place = ns.BossPlaces[inst.map] and ns.BossPlaces[inst.map][boss.name]
	if place and not entry.compact then
		GameTooltip:AddLine(L["Right-click: show it on the map"], 0.5, 0.5, 0.5)
	end
	GameTooltip:Show()
end

function InstanceView:Create(parent, compact)
	local view = CreateFrame("Frame", nil, parent)
	Mixin(view, Methods)
	view.compact = compact
	view.filter = ""
	view.openQuests = {}

	view.title = view:CreateFontString(nil, "OVERLAY", compact and "GameFontNormal" or "GameFontNormalLarge")
	view.title:SetPoint("TOPLEFT", 6, -6)
	view.title:SetPoint("TOPRIGHT", compact and -110 or -6, -6)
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
	view.tabs[1]:SetPoint("TOPLEFT", view, "TOPLEFT", 4, -44)

	view.list = Widgets.List(view)
	view.list:SetPoint("TOPLEFT", 0, -72)
	view.list:SetPoint("BOTTOMRIGHT", -Widgets.BAR_ROOM, 2)

	if not compact then
		view.map = ns.MapView:Create(view)
		view.map:SetPoint("TOPLEFT", 0, -72)
		view.map:SetPoint("BOTTOMRIGHT", 0, 2)
		view.map:Hide()
	end

	ns.On("Changed", function()
		if view:IsVisible() and view.inst then
			view:Refresh(true)
		end
	end)
	view:SetTab(compact and ns.db.dockTab or ns.db.instanceTab)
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
	self.info:SetText(table.concat(parts, "  ·  "))
	if self.map then
		self.map:SetInstance(inst, function(boss)
			self:FocusBoss(boss)
		end)
	end
	self:Refresh(keepScroll)
end

function Methods:SetTab(key)
	if key == "map" and not self.map then
		key = "loot"
	end
	if key ~= "loot" and key ~= "quests" and key ~= "map" then
		key = "loot"
	end
	self.tab = key
	if self.compact then
		ns.db.dockTab = key
	else
		ns.db.instanceTab = key
	end
	self.tabs.Select(key)
	self.list:SetShown(key ~= "map")
	if self.map then
		self.map:SetShown(key == "map")
	end
	self:Refresh()
end

function Methods:SetFilter(text)
	self.filter = text or ""
	self:Refresh()
end

-- Opens a boss's loot, unfolded, at the top.
function Methods:FocusBoss(boss)
	ns.db.collapsed[FoldKey(self.inst, boss)] = false
	if self.tab ~= "loot" then
		self:SetTab("loot")
	else
		self:Refresh(true)
	end
	self.list:ScrollTo(function(entry)
		return entry.kind == "header" and entry.boss == boss
	end)
end

function Methods:LootEntries()
	local inst, filter = self.inst, self.filter
	local entries = {}
	local refresh = function()
		self:Refresh(true)
	end
	for _, boss in ipairs(inst.bosses) do
		local items = {}
		local bossMatches = filter ~= "" and Widgets.Matches(filter, ns.BossName(boss), boss.name)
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
			entries[#entries + 1] = {
				kind = "header",
				boss = boss,
				inst = inst,
				compact = self.compact,
				text = name,
				right = #items > 0 and tostring(#items) or nil,
				folded = FoldState(#items > 0, folded),
				onEnter = BossEnter,
				onClick = function(entry, button)
					if button == "RightButton" and self.map then
						self:SetTab("map")
						return
					end
					local key = FoldKey(inst, entry.boss)
					ns.db.collapsed[key] = not Folded(inst, entry.boss)
					refresh()
				end,
			}
			if #items == 0 then
				entries[#entries + 1] = { kind = "text", text = L["No loot seen yet."], font = "GameFontDisable", indent = 1 }
			elseif not folded then
				for _, i in ipairs(items) do
					entries[#entries + 1] = Views.ItemEntry(boss.loot[i], boss.loot[i + 1], { seen = boss.seen })
				end
			end
		end
	end
	if #entries == 0 then
		entries[1] = { kind = "text", text = L["Nothing here matches."], font = "GameFontDisable" }
	end
	return entries
end

function Methods:QuestEntries()
	local entries, count = Views.QuestEntries(self.inst.quests or {}, self.openQuests, self.filter, function()
		self:Refresh(true)
	end)
	if count == 0 then
		entries[#entries + 1] = {
			kind = "text",
			font = "GameFontDisable",
			text = (#(self.inst.quests or {}) == 0) and L["No quests known for it."] or L["No quests here for your character (the settings can show the other side's and classes')."],
		}
	end
	return entries
end

function Methods:Refresh(keepScroll)
	if not self.inst then
		return
	end
	if self.tab == "map" then
		return
	end
	local entries = self.tab == "quests" and self:QuestEntries() or self:LootEntries()
	self.list:SetEntries(entries, keepScroll)
end
