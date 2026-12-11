-- What the browser's tabs list. Each tab is a provider:
--   label           the tab's name
--   instances       the tab lists dungeons or raids (the browser shows them in an InstanceView)
--   Nav(filter)     the entries of the list on the left; each has key (what it opens) and text
--   Content(key, filter, state, refresh)
--                   title, info and the entries of what that key opens (the other tabs)
-- state is a table the browser keeps per tab (open quest chains); refresh() redraws.

local _, ns = ...
local L = ns.L
local Widgets = ns.Widgets
local Views = ns.Views

local Providers = {}
ns.Providers = Providers

local GREY = { 0.6, 0.6, 0.6 }

local function InstanceKey(inst)
	return inst.map .. ":" .. inst.name
end
ns.InstanceKey = InstanceKey

function ns.InstanceByKey(key)
	for _, inst in ipairs(ns.Instances) do
		if InstanceKey(inst) == key then
			return inst
		end
	end
end

local function Header(text, right)
	return { kind = "header", text = text, right = right }
end

local function Note(text)
	return { kind = "text", text = text, font = "GameFontDisable" }
end

-- A creature's row: its name and where it is; right-click puts a waypoint on it.
local function NPCEntry(id, extra)
	local ref = "n" .. id
	local name, uiMap, x, y = ns.Place(ref)
	local entry = {
		text = name,
		sub = ns.MapName(uiMap) and ns.PlaceText(ref):gsub("^.- — ", "") or L["Where it is isn't known"],
		icon = "Interface\\Icons\\INV_Misc_Bag_10",
		onEnter = function(_, row)
			GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
			GameTooltip:AddLine(name, 1, 0.82, 0)
			GameTooltip:AddLine(ns.PlaceText(ref), 1, 1, 1, true)
			if uiMap then
				GameTooltip:AddLine(L["Click: waypoint"], 0.5, 0.5, 0.5)
			end
			GameTooltip:Show()
		end,
		onClick = function()
			if uiMap then
				ns.Waypoint(uiMap, x, y, name)
			end
		end,
	}
	if extra then
		for key, value in pairs(extra) do
			entry[key] = value
		end
	end
	return entry
end
ns.Views.NPCEntry = NPCEntry

------------------------------------------------------------------------
-- Dungeons and raids
------------------------------------------------------------------------

local function InstanceNav(raids)
	return function(filter)
		local entries = {}
		for _, inst in ipairs(ns.Instances) do
			if (inst.raid and true or false) == raids and Widgets.Matches(filter, ns.InstanceName(inst), inst.name) then
				local right
				if inst.world then
					right = ""
				elseif inst.min == inst.max then
					right = tostring(inst.max)
				else
					right = inst.min .. "–" .. inst.max
				end
				entries[#entries + 1] = { key = InstanceKey(inst), text = ns.InstanceName(inst), right = right, inst = inst }
			end
		end
		return entries
	end
end

Providers.dungeons = { label = L["Dungeons"], instances = true, Nav = InstanceNav(false) }
Providers.raids = { label = L["Raids"], instances = true, Nav = InstanceNav(true) }

------------------------------------------------------------------------
-- Professions
------------------------------------------------------------------------

local GetSpellName = (C_Spell and C_Spell.GetSpellName) or function(id)
	return (GetSpellInfo(id))
end
local GetSpellTexture = (C_Spell and C_Spell.GetSpellTexture) or _G.GetSpellTexture

local TIERS = {
	{ 0, L["Apprentice"] }, { 75, L["Journeyman"] }, { 150, L["Expert"] }, { 225, L["Artisan"] }, { 300, L["Master"] },
}

local function TierOf(skill)
	local tier = 1
	for i, t in ipairs(TIERS) do
		if skill >= t[1] then
			tier = i
		end
	end
	return tier
end

local function SkillColors(recipe)
	local parts = { ("|cffff8040%d|r"):format(recipe.k or 0) }
	if recipe.y then
		parts[#parts + 1] = ("|cffffff00%d|r"):format(recipe.y)
		local green = recipe.g and math.floor((recipe.y + recipe.g) / 2)
		if green then
			parts[#parts + 1] = ("|cff40c040%d|r"):format(green)
		end
	end
	if recipe.g then
		parts[#parts + 1] = ("|cff808080%d|r"):format(recipe.g)
	end
	return table.concat(parts, " ")
end

local function SourceLines(item)
	local lines = {}
	for _, source in ipairs(ns.RecipeSources[item] or {}) do
		if source[1] == "v" then
			lines[#lines + 1] = L["Sold by %s"]:format(ns.PlaceText("n" .. source[2]))
		elseif source[1] == "d" then
			local chance = ns.ChanceText(source[3])
			lines[#lines + 1] = L["Dropped by %s"]:format(ns.PlaceText("n" .. source[2])) .. (chance and (" (" .. chance .. ")") or "")
		end
	end
	return lines
end

local function RecipeSourceText(recipe)
	if recipe.r then
		local first = ns.RecipeSources[recipe.r] and ns.RecipeSources[recipe.r][1]
		local how = first and (first[1] == "v" and L["vendor"] or L["drop"]) or nil
		return L["Recipe: %s"]:format(ns.ItemName(recipe.r)) .. (how and (" (" .. how .. ")") or "")
	elseif recipe.t then
		return L["Trainer"]
	end
	return nil
end

local function RecipeEnter(entry, row)
	local recipe = entry.recipe
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	ns.ownTooltip = true   -- (until the tooltip hides: Tooltip.lua)
	if recipe.i then
		pcall(GameTooltip.SetItemByID, GameTooltip, recipe.i)
	else
		pcall(GameTooltip.SetSpellByID, GameTooltip, recipe.s)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(L["Skill: %s"]:format(SkillColors(recipe)), 1, 1, 1)
	if recipe.re then
		GameTooltip:AddLine(L["Reagents:"], 1, 0.82, 0)
		for i = 1, #recipe.re, 2 do
			GameTooltip:AddLine(("  %d × %s"):format(recipe.re[i + 1], ns.ItemText(recipe.re[i])), 1, 1, 1)
		end
	end
	if recipe.r then
		GameTooltip:AddLine(L["Recipe: %s"]:format(ns.ItemText(recipe.r)), 1, 1, 1, true)
		for _, line in ipairs(SourceLines(recipe.r)) do
			GameTooltip:AddLine("  " .. line, 0.8, 0.8, 0.8, true)
		end
	elseif recipe.t then
		GameTooltip:AddLine(L["A trainer teaches it"], 0.8, 0.8, 0.8)
	end
	GameTooltip:AddLine(L["Shift-click: link it · Right-click: waypoint to its recipe's vendor"], 0.5, 0.5, 0.5, true)
	GameTooltip:Show()
end

local function RecipeClick(entry, button)
	local recipe = entry.recipe
	if button == "RightButton" then
		for _, source in ipairs(recipe.r and ns.RecipeSources[recipe.r] or {}) do
			local name, uiMap, x, y = ns.Place("n" .. source[2])
			if uiMap then
				ns.Waypoint(uiMap, x, y, name)
				return
			end
		end
		return
	end
	ns.ItemClick(recipe.i or recipe.r or 0)
end

Providers.professions = {
	label = L["Professions"],
	Nav = function(filter)
		local entries = {}
		for _, prof in ipairs(ns.Professions) do
			if Widgets.Matches(filter, ns.SkillName(prof), prof.name) then
				entries[#entries + 1] = { key = prof.id, text = ns.SkillName(prof), icon = prof.icon, right = tostring(#prof.recipes) }
			end
		end
		return entries
	end,
	Content = function(key, filter)
		local prof
		for _, p in ipairs(ns.Professions) do
			if p.id == key then
				prof = p
			end
		end
		if not prof then
			return "", "", {}
		end
		local entries, tier = {}, nil
		local count = 0
		for _, recipe in ipairs(prof.recipes) do
			local name = GetSpellName(recipe.s) or ("#" .. recipe.s)
			local quality = recipe.i and ns.Quality(recipe.i) or 1
			if quality >= (ns.db.minQuality or 0) and Widgets.Matches(filter, name, recipe.i and ns.ItemName(recipe.i), recipe.i and ns.ItemNames[recipe.i]) then
				local t = TierOf(recipe.k or 0)
				if t ~= tier then
					tier = t
					entries[#entries + 1] = Header(TIERS[t][2], TIERS[t][1] > 0 and (TIERS[t][1] .. "+") or nil)
				end
				local r, g, b = ns.QualityColor(quality)
				local icon = recipe.i and select(3, ns.Item(recipe.i)) or (GetSpellTexture and GetSpellTexture(recipe.s)) or 134400
				entries[#entries + 1] = {
					recipe = recipe,
					icon = icon,
					quality = quality,
					text = name,
					textColor = { r, g, b },
					sub = RecipeSourceText(recipe),
					right = SkillColors(recipe),
					onEnter = RecipeEnter,
					onClick = RecipeClick,
				}
				count = count + 1
			end
		end
		if count == 0 then
			entries[#entries + 1] = Note(L["Nothing here matches."])
		end
		return ns.SkillName(prof), L["%d recipes"]:format(#prof.recipes), entries
	end,
}

------------------------------------------------------------------------
-- Factions
------------------------------------------------------------------------

local function StandingEntries(entries, faction, filter)
	local standing, count = nil, 0
	local mine = ns.Standing(faction.id)
	for i = 1, #faction.items, 2 do
		local need, id = faction.items[i], faction.items[i + 1]
		if Views.ItemShown(id, filter) then
			if need ~= standing then
				standing = need
				local label = ns.StandingName(need)
				if mine and mine >= need then
					label = label .. "  |TInterface\\RaidFrame\\ReadyCheck-Ready:0|t"
				end
				entries[#entries + 1] = Header(label)
			end
			entries[#entries + 1] = Views.ItemEntry(id, nil, { iconGrey = mine ~= nil and mine < need })
			count = count + 1
		end
	end
	return count
end

local function FactionByID(id)
	for _, faction in ipairs(ns.Factions) do
		if faction.id == id then
			return faction
		end
	end
end

Providers.factions = {
	label = L["Factions"],
	Nav = function(filter)
		local groups, order = {}, {}
		for _, faction in ipairs(ns.Factions) do
			local name = ns.FactionName(faction.id, faction.name)
			if Widgets.Matches(filter, name, faction.name) then
				local group = ns.FactionGroups[faction.parent] and faction.parent or 0
				if not groups[group] then
					groups[group] = {}
					order[#order + 1] = group
				end
				local mine = ns.Standing(faction.id)
				table.insert(groups[group], { key = faction.id, text = name, right = mine and ns.StandingName(mine) or nil, indent = 1 })
			end
		end
		table.sort(order, function(a, b)
			if a == 0 or b == 0 then
				return b == 0 and a ~= 0
			end
			return ns.FactionName(a, ns.FactionGroups[a]) < ns.FactionName(b, ns.FactionGroups[b])
		end)
		local entries = {}
		for _, group in ipairs(order) do
			entries[#entries + 1] = Header(group == 0 and L["Other"] or ns.FactionName(group, ns.FactionGroups[group]))
			table.sort(groups[group], function(a, b)
				return a.text < b.text
			end)
			for _, entry in ipairs(groups[group]) do
				entries[#entries + 1] = entry
			end
		end
		return entries
	end,
	Content = function(key, filter)
		local faction = FactionByID(key)
		if not faction then
			return "", "", {}
		end
		local entries = {}
		if #faction.vendors > 0 and filter == "" then
			entries[#entries + 1] = Header(L["Quartermasters"])
			for _, npc in ipairs(faction.vendors) do
				entries[#entries + 1] = NPCEntry(npc)
			end
		end
		if StandingEntries(entries, faction, filter) == 0 then
			entries[#entries + 1] = Note(L["Nothing here matches."])
		end
		local mine = ns.Standing(faction.id)
		local info = mine and L["Your standing: %s"]:format(ns.StandingName(mine)) or L["You haven't met this faction yet"]
		return ns.FactionName(faction.id, faction.name), info, entries
	end,
}

------------------------------------------------------------------------
-- PvP
------------------------------------------------------------------------

local function RankName(rank)
	local title = _G["PVP_RANK_" .. rank .. "_0"]
	local number = L["Rank %d"]:format(rank - 4)
	if type(title) == "string" and title ~= "" then
		return number .. ": " .. title
	end
	return number
end

local function BattlegroundName(bg)
	return (ns.Names.inst and ns.Names.inst[bg.gfa]) or (GetRealZoneText and GetRealZoneText(bg.map) ~= "" and GetRealZoneText(bg.map)) or bg.name
end

Providers.pvp = {
	label = L["PvP"],
	Nav = function(filter)
		local entries = {}
		if Widgets.Matches(filter, L["PvP ranks"]) then
			entries[#entries + 1] = { key = "ranks", text = L["PvP ranks"], icon = "Interface\\PvPRankBadges\\PvPRank06" }
		end
		if #ns.PvP.honor > 0 and Widgets.Matches(filter, L["Bought with honor"]) then
			entries[#entries + 1] = { key = "honor", text = L["Bought with honor"], icon = "Interface\\Icons\\Achievement_BG_KillXEnemies_GeneralsRoom" }
		end
		for _, bg in ipairs(ns.PvP.battlegrounds) do
			local name = BattlegroundName(bg)
			if Widgets.Matches(filter, name, bg.name) then
				entries[#entries + 1] = { key = "bg:" .. bg.map, text = name, right = bg.min .. "–" .. bg.max }
			end
		end
		return entries
	end,
	Content = function(key, filter)
		local entries = {}
		if key == "ranks" then
			local ranks = {}
			for rank in pairs(ns.PvP.ranks) do
				ranks[#ranks + 1] = rank
			end
			table.sort(ranks)
			for _, rank in ipairs(ranks) do
				local header = false
				for _, id in ipairs(ns.PvP.ranks[rank]) do
					if Views.ItemShown(id, filter) then
						if not header then
							entries[#entries + 1] = Header(RankName(rank))
							header = true
						end
						entries[#entries + 1] = Views.ItemEntry(id)
					end
				end
			end
			if #entries == 0 then
				entries[1] = Note(L["Nothing here matches."])
			end
			return L["PvP ranks"], L["Items for an honor rank"], entries
		elseif key == "honor" then
			for _, row in ipairs(ns.PvP.honor) do
				if Views.ItemShown(row[1], filter) then
					entries[#entries + 1] = Views.ItemEntry(row[1], nil, {
						right = L["%d honor"]:format(row[2]),
						lines = { { L["Sold by %s"]:format(ns.PlaceText("n" .. row[3])), 0.8, 0.8, 0.8 } },
					})
				end
			end
			if #entries == 0 then
				entries[1] = Note(L["Nothing here matches."])
			end
			return L["Bought with honor"], L["What honor buys, and from whom"], entries
		end
		local map = tonumber(tostring(key):match("^bg:(%d+)$"))
		for _, bg in ipairs(ns.PvP.battlegrounds) do
			if bg.map == map then
				local count = 0
				for _, fid in ipairs(bg.factions or {}) do
					local faction = FactionByID(fid)
					if faction then
						entries[#entries + 1] = Header(ns.FactionName(faction.id, faction.name))
						if #faction.vendors > 0 and filter == "" then
							for _, npc in ipairs(faction.vendors) do
								entries[#entries + 1] = NPCEntry(npc, { indent = 1 })
							end
						end
						count = count + StandingEntries(entries, faction, filter)
					end
				end
				if count == 0 then
					entries[#entries + 1] = Note(L["Nothing here matches."])
				end
				local info = L["Levels %d–%d"]:format(bg.min, bg.max) .. "  ·  " .. L["%s players"]:format(bg.size)
				return BattlegroundName(bg), info, entries
			end
		end
		return "", "", entries
	end,
}

------------------------------------------------------------------------
-- Holidays
------------------------------------------------------------------------

Providers.events = {
	label = L["Holidays"],
	Nav = function(filter)
		local entries = {}
		for _, event in ipairs(ns.Events) do
			local name = ns.EventName(event)
			if Widgets.Matches(filter, name, event.name) then
				entries[#entries + 1] = { key = event.id, text = name, right = tostring(#event.quests + #event.items) }
			end
		end
		table.sort(entries, function(a, b)
			return a.text < b.text
		end)
		return entries
	end,
	Content = function(key, filter, state, refresh)
		local event
		for _, e in ipairs(ns.Events) do
			if e.id == key then
				event = e
			end
		end
		if not event then
			return "", "", {}
		end
		state.open = state.open or {}
		local entries = {}
		if #event.quests > 0 then
			entries[#entries + 1] = Header(L["Quests"])
			local _, count = Views.QuestEntries(event.quests, state.open, filter, refresh, entries)
			if count == 0 then
				entries[#entries + 1] = Note(L["No quests here for your character."])
			end
		end
		local header = false
		for _, id in ipairs(event.items) do
			if Views.ItemShown(id, filter) then
				if not header then
					entries[#entries + 1] = Header(L["Items"])
					header = true
				end
				entries[#entries + 1] = Views.ItemEntry(id)
			end
		end
		return ns.EventName(event), L["%d quests, %d items"]:format(#event.quests, #event.items), entries
	end,
}

------------------------------------------------------------------------
-- The search over everything
------------------------------------------------------------------------

local MAX = 150

-- Where a source lives in the browser: tab, key, and the boss to open.
function ns.SourceTarget(source)
	local kind = source.kind
	if kind == "boss" then
		return source.inst.raid and "raids" or "dungeons", InstanceKey(source.inst), source.boss
	elseif kind == "craft" or kind == "recipe" then
		return "professions", source.prof.id
	elseif kind == "faction" then
		return "factions", source.faction.id
	elseif kind == "rank" then
		return "pvp", "ranks"
	elseif kind == "honor" then
		return "pvp", "honor"
	elseif kind == "event" then
		return "events", source.event.id
	end
end

-- Where a quest is listed: a dungeon's tab or a holiday's.
local questHome
local function QuestHome(id)
	if not questHome then
		questHome = {}
		for _, inst in ipairs(ns.Instances) do
			for _, q in ipairs(inst.quests or {}) do
				questHome[q] = questHome[q] or { inst.raid and "raids" or "dungeons", InstanceKey(inst), ns.InstanceName(inst) }
			end
		end
		for _, event in ipairs(ns.Events) do
			for _, q in ipairs(event.quests) do
				questHome[q] = questHome[q] or { "events", event.id, ns.EventName(event) }
			end
		end
	end
	return questHome[id]
end

-- The search's results: items, bosses, dungeons and quests whose names have the text in them.
-- go(tab, key, boss) opens one.
function ns.SearchEntries(filter, go)
	local entries = {}
	-- dungeons and bosses
	local places = {}
	for _, inst in ipairs(ns.Instances) do
		if Widgets.Matches(filter, ns.InstanceName(inst), inst.name) then
			places[#places + 1] = {
				text = ns.InstanceName(inst),
				sub = inst.raid and L["Raid"] or L["Dungeon"],
				icon = "Interface\\Icons\\INV_Misc_Map_01",
				onClick = function()
					go(inst.raid and "raids" or "dungeons", InstanceKey(inst))
				end,
			}
		end
		for _, boss in ipairs(inst.bosses) do
			if not boss.trash and not boss.shared and Widgets.Matches(filter, ns.BossName(boss), boss.name) then
				places[#places + 1] = {
					text = ns.BossName(boss),
					sub = ns.InstanceName(inst),
					icon = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull",
					onClick = function()
						go(inst.raid and "raids" or "dungeons", InstanceKey(inst), boss)
					end,
				}
			end
		end
	end
	if #places > 0 then
		entries[#entries + 1] = Header(L["Dungeons and bosses"], tostring(#places))
		for i = 1, math.min(#places, 40) do
			entries[#entries + 1] = places[i]
		end
	end
	-- items
	-- (all the matches, the best first, then the first MAX: by the data's quality and name, so the
	-- game isn't asked for every match)
	local items = {}
	for id in pairs(Views.AllSources()) do
		if Views.ItemFound(id, filter) then
			items[#items + 1] = id
		end
	end
	table.sort(items, function(a, b)
		local qa, qb = ns.ItemQuality[a] or 1, ns.ItemQuality[b] or 1
		if qa ~= qb then
			return qa > qb
		end
		local na, nb = ns.ItemNames[a] or "", ns.ItemNames[b] or ""
		if na ~= nb then
			return na < nb
		end
		return a < b
	end)
	local found = #items
	for i = #items, MAX + 1, -1 do
		items[i] = nil
	end
	if #items > 0 then
		entries[#entries + 1] = Header(L["Items"], found > MAX and (MAX .. "+") or tostring(found))
		for _, id in ipairs(items) do
			local list = Views.Sources(id)
			local lines = {}
			for i, source in ipairs(list) do
				if i > 8 then
					lines[#lines + 1] = { "…", 0.7, 0.7, 0.7 }
					break
				end
				lines[#lines + 1] = { Views.SourceText(source), 0.8, 0.8, 0.8 }
			end
			local entry = Views.ItemEntry(id, nil, {
				sub = Views.SourceText(list[1]),
				right = #list > 1 and ("+" .. (#list - 1)) or nil,
				lines = lines,
				onPlainClick = function()
					go(ns.SourceTarget(list[1]))
				end,
			})
			entries[#entries + 1] = entry
		end
	end
	-- quests
	-- (the data's English title, and the game's own where it already has the quest: it isn't asked
	-- for every quest)
	local GetTitle = C_QuestLog and C_QuestLog.GetTitleForQuestID
	local quests = {}
	for id, quest in pairs(ns.Quests) do
		if QuestHome(id) and ns.QuestForMe(id)
			and (Widgets.Matches(filter, quest.t) or (GetTitle and Widgets.Matches(filter, GetTitle(id)))) then
			quests[#quests + 1] = id
		end
	end
	table.sort(quests, function(a, b)
		local la, lb = ns.Quests[a].l or 0, ns.Quests[b].l or 0
		if la ~= lb then
			return la < lb
		end
		return a < b
	end)
	for i = #quests, 61, -1 do
		quests[i] = nil
	end
	if #quests > 0 then
		entries[#entries + 1] = Header(L["Quests"], tostring(#quests))
		for _, id in ipairs(quests) do
			local home = QuestHome(id)
			entries[#entries + 1] = Views.QuestEntry(id, {
				sub = home[3],
				onClick = function(_, button)
					if button == "RightButton" then
						Views.QuestWaypoint(id)
					else
						go(home[1], home[2], nil, id)
					end
				end,
			})
		end
	end
	if #entries == 0 then
		entries[1] = Note(L["Nothing found. Item names the game hasn't loaded yet are searched in English."])
	end
	return entries
end

ns.GREY = GREY
