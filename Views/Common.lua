-- What the views share: an item's row and tooltip, a quest's row, tooltip and chain, and the index
-- of where every item comes from (the search and the item tooltips read it).

local _, ns = ...
local L = ns.L
local Widgets = ns.Widgets

local Views = {}
ns.Views = Views

------------------------------------------------------------------------
-- Items
------------------------------------------------------------------------

local GREY = { 0.6, 0.6, 0.6 }

local function ItemEnter(entry, row)
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	ns.ownTooltip = true   -- (until the tooltip hides: Tooltip.lua)
	local ok = pcall(GameTooltip.SetItemByID, GameTooltip, entry.item)
	if not ok then
		GameTooltip:AddLine(ns.ItemName(entry.item))
	end
	local chance = entry.chance
	if chance and chance > 0 then
		if entry.seen and entry.seen > 0 then
			GameTooltip:AddLine(L["Drop chance %s: seen in WoW Forever (%d loot windows)"]:format(ns.ChanceText(chance), entry.seen), 0.5, 0.9, 0.5, true)
		else
			GameTooltip:AddLine(L["Drop chance %s: seen in WoW Forever"]:format(ns.ChanceText(chance)), 0.5, 0.9, 0.5, true)
		end
	elseif chance and chance < 0 then
		GameTooltip:AddLine(L["Drop chance %s: the classic loot table's"]:format(ns.ChanceText(-chance)), 0.7, 0.7, 0.7, true)
	elseif entry.chance == 0 then
		GameTooltip:AddLine(L["Drop chance not known"], 0.7, 0.7, 0.7, true)
	end
	for _, line in ipairs(entry.lines or {}) do
		GameTooltip:AddLine(line[1], line[2] or 1, line[3] or 1, line[4] or 1, true)
	end
	GameTooltip:AddLine(L["Shift-click: link it · Ctrl-click: try it on"], 0.5, 0.5, 0.5)
	GameTooltip:Show()
	if IsModifiedClick and IsModifiedClick("DRESSUP") and ShowInspectCursor then
		ShowInspectCursor()
	end
end

local function ItemClick(entry, button)
	if ns.ItemClick(entry.item) then
		return
	end
	if entry.onPlainClick then
		entry.onPlainClick(entry, button)
	end
end

-- A row for an item: its icon, name in its quality's colour, what kind of item it is under it, and
-- on the right `right` (or its drop chance).
function Views.ItemEntry(id, chance, extra)
	local name, quality, icon = ns.Item(id)
	local r, g, b = ns.QualityColor(quality)
	local entry = {
		item = id,
		chance = chance,
		icon = icon,
		quality = quality,
		text = name,
		textColor = { r, g, b },
		sub = ns.ItemKind(id),
		right = ns.ChanceText(chance),
		rightColor = chance and chance < 0 and GREY or nil,
		onEnter = ItemEnter,
		onClick = ItemClick,
	}
	if extra then
		for key, value in pairs(extra) do
			entry[key] = value
		end
	end
	return entry
end

-- Whether an item matches a search over every item, without asking the game for the thousands it
-- hasn't loaded: the data's English name, and the game's own once it has the item.
local IsCached = C_Item and C_Item.IsItemDataCachedByID
function Views.ItemFound(id, filter)
	if (ns.ItemQuality[id] or 1) < (ns.db.minQuality or 0) then
		return false
	end
	if Widgets.Matches(filter, ns.ItemNames[id]) then
		return true
	end
	if IsCached and IsCached(id) then
		return Widgets.Matches(filter, (ns.Item(id)))
	end
	return false
end

-- Whether an item passes the quality filter and the search.
function Views.ItemShown(id, filter)
	local name, quality = ns.Item(id)
	if quality < (ns.db.minQuality or 0) then
		return false
	end
	return Widgets.Matches(filter, name, ns.ItemNames[id])
end

------------------------------------------------------------------------
-- Quests
------------------------------------------------------------------------

local STATUS = {
	done = "Interface\\RaidFrame\\ReadyCheck-Ready",
	active = "Interface\\GossipFrame\\ActiveQuestIcon",
	ready = "Interface\\GossipFrame\\AvailableQuestIcon",
	low = "Interface\\GossipFrame\\AvailableQuestIcon",
	locked = "Interface\\GossipFrame\\AvailableQuestIcon",
}
local STATE_TEXT = {
	done = "Done",
	active = "In your quest log",
	ready = "You can take it",
	low = "Your level is too low for it",
	locked = "Needs other quests first",
}
local OBJECTIVE = { k = "Kill: %s", i = "Get: %s", o = "Use: %s" }

local function Titles(list)
	local names = {}
	for i, id in ipairs(list) do
		if i > 4 then
			names[#names + 1] = "…"
			break
		end
		names[#names + 1] = ns.QuestTitle(id)
	end
	return table.concat(names, ", ")
end

function Views.QuestTooltip(id, owner)
	local quest = ns.Quests[id]
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:AddLine(ns.QuestTitle(id), 1, 0.82, 0, true)
	if not quest then
		GameTooltip:Show()
		return
	end
	local level = (quest.l and quest.l > 0) and quest.l or nil
	if level and quest.m and quest.m > 0 then
		GameTooltip:AddLine(L["Level %d, from level %d"]:format(level, quest.m), 1, 1, 1)
	elseif level then
		GameTooltip:AddLine(L["Level %d"]:format(level), 1, 1, 1)
	end
	local state = ns.QuestState(id)
	GameTooltip:AddLine(L[STATE_TEXT[state]], state == "done" and 0.4 or 0.8, state == "done" and 0.9 or 0.8, state == "done" and 0.4 or 0.8)
	if quest.rep then
		GameTooltip:AddLine(L["Repeatable"], 0.5, 0.8, 1)
	end
	for _, ref in ipairs(quest.s or {}) do
		GameTooltip:AddLine(L["Starts: %s"]:format(ns.PlaceText(ref)), 1, 1, 1, true)
	end
	for _, ref in ipairs(quest.e or {}) do
		GameTooltip:AddLine(L["Ends: %s"]:format(ns.PlaceText(ref)), 1, 1, 1, true)
	end
	if quest.o then
		GameTooltip:AddLine(" ")
		for _, objective in ipairs(quest.o) do
			local kind, target, count = objective:match("^(%a)(%d+)x?(%d*)$")
			target = tonumber(target)
			local format = OBJECTIVE[kind]
			if format and target then
				local name = kind == "k" and ns.NPCName(target) or kind == "i" and ns.ItemText(target) or ns.ObjectName(target)
				local line = L[format]:format(name)
				if count and count ~= "" then
					line = line .. " ×" .. count
				end
				GameTooltip:AddLine(line, 0.85, 0.85, 0.85, true)
			end
		end
	end
	if quest.r or quest.ch then
		GameTooltip:AddLine(" ")
		for _, item in ipairs(quest.r or {}) do
			GameTooltip:AddLine(L["Reward: %s"]:format(ns.ItemText(item)), 1, 1, 1, true)
		end
		if quest.ch then
			local names = {}
			for _, item in ipairs(quest.ch) do
				names[#names + 1] = ns.ItemText(item)
			end
			GameTooltip:AddLine(L["Choose one: %s"]:format(table.concat(names, ", ")), 1, 1, 1, true)
		end
	end
	if quest.p or quest.a or quest.b then
		GameTooltip:AddLine(" ")
		if quest.p then
			GameTooltip:AddLine(L["Needs first: %s"]:format(Titles(quest.p)), 1, 0.5, 0.25, true)
		end
		if quest.a then
			GameTooltip:AddLine(L["Needs one of: %s"]:format(Titles(quest.a)), 1, 0.5, 0.25, true)
		end
		if quest.b then
			GameTooltip:AddLine(L["Led to by: %s"]:format(Titles(quest.b)), 0.7, 0.7, 0.7, true)
		end
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(L["Click: its chain · Right-click: waypoint to who gives it"], 0.5, 0.5, 0.5, true)
	GameTooltip:Show()
end

-- The waypoint to whoever gives the quest (the first of them with a place in the open world).
function Views.QuestWaypoint(id)
	local quest = ns.Quests[id]
	for _, ref in ipairs(quest and quest.s or {}) do
		local name, uiMap, x, y = ns.Place(ref)
		if uiMap and x then
			return ns.Waypoint(uiMap, x, y, name)
		end
	end
	ns.Print(L["Where this quest starts isn't known (inside a dungeon, or from an item)."])
	return false
end

-- The chain a quest is in: every quest it needs first (theirs too), itself, then those that follow
-- it; only quests for the player's side and class. Returns the IDs in order and how each is
-- needed ("any": one of several, "lead": a lead-in).
function Views.Chain(id)
	local order, seen, how = {}, {}, {}
	local function Before(q, depth)
		if seen[q] or depth > 30 then
			return
		end
		local quest = ns.Quests[q]
		if not quest or (q ~= id and not ns.QuestForMe(q)) then
			return
		end
		seen[q] = true
		for _, pre in ipairs(quest.p or {}) do
			Before(pre, depth + 1)
		end
		for _, pre in ipairs(quest.a or {}) do
			if not seen[pre] then
				how[pre] = how[pre] or "any"
			end
			Before(pre, depth + 1)
		end
		for _, pre in ipairs(quest.b or {}) do
			if not seen[pre] then
				how[pre] = how[pre] or "lead"
			end
			Before(pre, depth + 1)
		end
		order[#order + 1] = q
	end
	Before(id, 0)
	local function After(q, depth)
		if depth > 12 then
			return
		end
		for _, nextID in ipairs(ns.QuestsAfter(q)) do
			if not seen[nextID] and ns.QuestForMe(nextID) then
				seen[nextID] = true
				order[#order + 1] = nextID
				After(nextID, depth + 1)
			end
		end
	end
	After(id, 0)
	return order, how
end

local function QuestColor(id, state)
	if state == "done" then
		return { 0.5, 0.5, 0.5 }
	end
	local quest = ns.Quests[id]
	local level = quest and quest.l or 0
	if level > 0 and GetQuestDifficultyColor then
		local color = GetQuestDifficultyColor(level)
		if color then
			return { color.r, color.g, color.b }
		end
	end
	return { 1, 0.82, 0 }
end

local function GiverText(quest)
	local ref = quest and quest.s and quest.s[1]
	return ref and ns.PlaceText(ref) or nil
end

-- A quest's row; extra goes onto it.
function Views.QuestEntry(id, extra)
	local quest = ns.Quests[id]
	local state = ns.QuestState(id)
	local level = quest and quest.l or 0
	local entry = {
		quest = id,
		status = STATUS[state],
		statusGrey = state == "low" or state == "locked",
		text = (level > 0 and ("[" .. level .. "] ") or "") .. ns.QuestTitle(id),
		textColor = QuestColor(id, state),
		sub = GiverText(quest),
		onEnter = function(e, row)
			Views.QuestTooltip(e.quest, row)
		end,
	}
	if quest and quest.k == "r" then
		entry.right = L["Raid"]
	elseif quest and quest.rep then
		entry.right = L["Repeatable"]
	end
	if extra then
		for key, value in pairs(extra) do
			entry[key] = value
		end
	end
	return entry
end

-- Rows for a list of quests, sorted by level; a quest's chain opens under it on a click.
-- open: { [questID] = true } for the open chains (the view keeps it); refresh() redraws the view.
function Views.QuestEntries(ids, open, filter, refresh, entries)
	entries = entries or {}
	local shown = {}
	for _, id in ipairs(ids) do
		if ns.Quests[id] and ns.QuestForMe(id) and Widgets.Matches(filter, ns.QuestTitle(id), ns.Quests[id].t) then
			shown[#shown + 1] = id
		end
	end
	table.sort(shown, function(a, b)
		local qa, qb = ns.Quests[a], ns.Quests[b]
		if (qa.l or 0) ~= (qb.l or 0) then
			return (qa.l or 0) < (qb.l or 0)
		end
		return a < b
	end)
	for _, id in ipairs(shown) do
		local chain, how = Views.Chain(id)
		local hasChain = #chain > 1
		local folded
		if hasChain then
			folded = not open[id]
		end
		entries[#entries + 1] = Views.QuestEntry(id, {
			folded = folded,
			onClick = function(e, button)
				if button == "RightButton" then
					Views.QuestWaypoint(e.quest)
				elseif hasChain then
					open[e.quest] = not open[e.quest] or nil
					refresh()
				end
			end,
		})
		if hasChain and open[id] then
			for _, q in ipairs(chain) do
				local note = how[q] == "any" and L["one of"] or how[q] == "lead" and L["lead-in"] or nil
				local entry = Views.QuestEntry(q, {
					indent = 1,
					selected = q == id,
					onClick = function(e, button)
						if button == "RightButton" then
							Views.QuestWaypoint(e.quest)
						end
					end,
				})
				if note then
					entry.right = note
				end
				entries[#entries + 1] = entry
			end
		end
	end
	return entries, #shown
end

------------------------------------------------------------------------
-- Where items come from
------------------------------------------------------------------------

local sources

local function Add(id, source)
	local list = sources[id]
	if not list then
		list = {}
		sources[id] = list
	end
	list[#list + 1] = source
end

local function BuildSources()
	sources = {}
	for _, inst in ipairs(ns.Instances) do
		for _, boss in ipairs(inst.bosses) do
			for i = 1, #boss.loot, 2 do
				Add(boss.loot[i], { kind = "boss", inst = inst, boss = boss, chance = boss.loot[i + 1] })
			end
		end
	end
	for _, prof in ipairs(ns.Professions) do
		for _, recipe in ipairs(prof.recipes) do
			if recipe.i then
				Add(recipe.i, { kind = "craft", prof = prof, recipe = recipe })
			end
			if recipe.r then
				Add(recipe.r, { kind = "recipe", prof = prof, recipe = recipe })
			end
		end
	end
	for _, faction in ipairs(ns.Factions) do
		for i = 1, #faction.items, 2 do
			Add(faction.items[i + 1], { kind = "faction", faction = faction, standing = faction.items[i] })
		end
	end
	for rank, items in pairs(ns.PvP.ranks) do
		for _, id in ipairs(items) do
			Add(id, { kind = "rank", rank = rank })
		end
	end
	for _, row in ipairs(ns.PvP.honor) do
		Add(row[1], { kind = "honor", honor = row[2], npc = row[3] })
	end
	for _, event in ipairs(ns.Events) do
		for _, id in ipairs(event.items) do
			Add(id, { kind = "event", event = event })
		end
	end
end

-- Everything known about where an item comes from, or nil.
function Views.Sources(id)
	if not sources then
		BuildSources()
	end
	return sources[id]
end

function Views.AllSources()
	if not sources then
		BuildSources()
	end
	return sources
end

-- One source as a line of text.
function Views.SourceText(source)
	local kind = source.kind
	if kind == "boss" then
		local text = ("%s — %s"):format(ns.BossName(source.boss), ns.InstanceName(source.inst))
		local chance = ns.ChanceText(source.chance)
		return chance and (text .. " (" .. chance .. ")") or text
	elseif kind == "craft" then
		return L["Made by %s (%d)"]:format(ns.SkillName(source.prof), source.recipe.k or 0)
	elseif kind == "recipe" then
		return L["Teaches %s (%d)"]:format(ns.SkillName(source.prof), source.recipe.k or 0)
	elseif kind == "faction" then
		return L["%s, %s"]:format(ns.FactionName(source.faction.id, source.faction.name), ns.StandingName(source.standing))
	elseif kind == "rank" then
		return L["PvP rank %d"]:format(source.rank - 4)
	elseif kind == "honor" then
		return L["%d honor"]:format(source.honor)
	elseif kind == "event" then
		return ns.EventName(source.event)
	end
	return "?"
end
