-- The professions' recipes come from LibForeverProfessions (Libs\LibForeverProfessions, embedded by the
-- packager; github.com/Danpiel/LibForeverProfessions), which dLootTable's build also makes
-- (tools/build_data.py --export-professions). This turns its records into the ones the views read:
--   ns.Professions = { { id, icon, name, recipes = { { s, i, k, e, y, g, r, t, a, re, st, sm, set, sl } } } }
--   ns.RecipeSources[recipe item] = { { "v", vendor } | { "q", quest } | { "d", creature, chance } | ... }
--   ns.VendorPrices[reagent] = copper
-- (Data/Professions.lua says what each field is), adds the drops only QuestieDB's traces know
-- (ns.RecipeSourcesExtra, which the library leaves out), and the creatures, objects, set names and
-- quests the library names that the addon's own data hasn't. It runs again at login when an addon loaded
-- later brought a newer copy of the library, whose data then wins.

local _, ns = ...

ns.Professions = ns.Professions or {}
ns.RecipeSources = ns.RecipeSources or {}
ns.VendorPrices = ns.VendorPrices or {}

local ipairs, pairs, wipe = ipairs, pairs, wipe or function(t)
	for k in pairs(t) do
		t[k] = nil
	end
	return t
end

-- the library's recipe fields -> the views'
local FIELDS = {
	spell = "s", item = "i", skill = "k", slot = "e", yellow = "y", grey = "g", recipeItem = "r", auto = "a",
	reagents = "re", stats = "st", statsMain = "sm", set = "set", bagSlots = "sl",
}

local function Library()
	return LibStub and LibStub("LibForeverProfessions-1.0", true)
end

local function Merge(list, extra)
	local have = {}
	for _, s in ipairs(list) do
		have[s[1] .. s[2]] = true
	end
	-- (before the count of all that drop it, which ends a list; the extra's count, made with the
	-- traces' creatures, replaces the library's)
	local count = list[#list] and list[#list][1] == "w" and table.remove(list)
	for _, s in ipairs(extra) do
		if s[1] == "w" then
			count = (not count or s[2] > count[2]) and s or count
		elseif not have[s[1] .. s[2]] then
			list[#list + 1] = s
		end
	end
	list[#list + 1] = count or nil
end

local filledFrom

local function Fill()
	local lib = Library()
	if not lib or lib.professions == filledFrom then
		return false
	end
	filledFrom = lib.professions
	local profs = wipe(ns.Professions)
	for _, prof in ipairs(lib.professions) do
		local recipes = {}
		for i, recipe in ipairs(prof.recipes) do
			local rec = {}
			for field, short in pairs(FIELDS) do
				rec[short] = recipe[field]
			end
			if recipe.trainer then
				rec.t = true
			end
			recipes[i] = rec
		end
		profs[#profs + 1] = { id = prof.id, icon = prof.icon, name = prof.name, recipes = recipes }
	end
	local sources = wipe(ns.RecipeSources)
	for item, list in pairs(lib.sources) do
		local copy = {}
		for i, s in ipairs(list) do
			copy[i] = s
		end
		sources[item] = copy
	end
	for item, extra in pairs(ns.RecipeSourcesExtra or {}) do
		if lib:GetRecipeTaughtBy(item) then
			sources[item] = sources[item] or {}
			Merge(sources[item], extra)
		end
	end
	local prices = wipe(ns.VendorPrices)
	for item, copper in pairs(lib.vendorPrices) do
		prices[item] = copper
	end
	ns.NPCs, ns.Objects, ns.ItemSets = ns.NPCs or {}, ns.Objects or {}, ns.ItemSets or {}
	for id, rec in pairs(lib.npcs) do
		ns.NPCs[id] = ns.NPCs[id] or rec
	end
	for id, rec in pairs(lib.objects) do
		ns.Objects[id] = ns.Objects[id] or rec
	end
	for id, name in pairs(lib.sets) do
		ns.ItemSets[id] = ns.ItemSets[id] or name
	end
	-- (a quest that gives a recipe, newer in the library than Data/Quests.lua)
	ns.Quests = ns.Quests or {}
	for id, quest in pairs(lib.quests) do
		ns.Quests[id] = ns.Quests[id] or { t = quest.title, l = quest.level, f = quest.side, s = quest.giver and { quest.giver } }
	end
	ns.ProfessionsVersion = lib.version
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
