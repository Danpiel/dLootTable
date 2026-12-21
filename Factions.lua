-- The factions come from LibForeverFactions (Libs\LibForeverFactions, embedded by the packager;
-- github.com/Danpiel/LibForeverFactions), which dLootTable's build also makes
-- (tools/build_data.py --export-factions). This turns its records into the ones the views read:
--   ns.Factions = { { id, name = English name, parent = its group (0: none), vendors = { who sells
--     its rewards }, items = { standing (4 Neutral .. 8 Exalted), item, ... } } }: the factions
--     whose standings reward something, by English name
--   ns.FactionGroups[group] = its English name: the groups those are in
-- and adds the quartermasters the addon's own data hasn't to ns.NPCs. The factions' names in the
-- game's language are the library's (ns.FactionName). It runs again at login when an addon loaded
-- later brought a newer copy of the library, whose data then wins.

local _, ns = ...

ns.Factions = ns.Factions or {}
ns.FactionGroups = ns.FactionGroups or {}

local ipairs, pairs, wipe = ipairs, pairs, wipe or function(t)
	for k in pairs(t) do
		t[k] = nil
	end
	return t
end

local NONE = {}

function ns.FactionLibrary()
	return LibStub and LibStub("LibForeverFactions-1.0", true)
end

local filledFrom

local function Fill()
	local lib = ns.FactionLibrary()
	if not lib or lib.factions == filledFrom then
		return false
	end
	filledFrom = lib.factions
	local byID = {}
	for _, faction in ipairs(lib.factions) do
		byID[faction.id] = faction
	end
	local factions, groups = wipe(ns.Factions), wipe(ns.FactionGroups)
	ns.NPCs = ns.NPCs or {}
	for _, faction in ipairs(lib.factions) do
		if faction.rewards then
			local group = faction.parent and byID[faction.parent]
			-- (the library's lists as they are: the views only read them)
			factions[#factions + 1] = {
				id = faction.id, name = faction.name, parent = group and group.id or 0, side = faction.side,
				vendors = faction.vendors or NONE, items = faction.rewards,
			}
			if group then
				groups[group.id] = group.name
			end
			for _, npc in ipairs(faction.vendors or NONE) do
				ns.NPCs[npc] = ns.NPCs[npc] or lib.npcs[npc]
			end
		end
	end
	ns.FactionsVersion = lib.version
	return true
end

Fill()

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function()
	if Fill() and ns.Fire then
		ns.Fire("Changed")
	end
end)
