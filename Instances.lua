-- The dungeons and raids, their bosses and what each drops come from LibForeverLoot (Libs\LibForeverLoot,
-- embedded by the packager; github.com/Danpiel/LibForeverLoot), which dLootTable's build also makes
-- (tools/build_data.py --export). This turns its records into the ones the views read, with what the
-- addon's own data adds to them (Data/Instances.lua, ns.InstanceExtras: the floors of the maps, the
-- quests, and the loot QuestieDB's traces add, which the library is built without; tools/instances.py
-- does the same in Python and says what each field is):
--   ns.Instances = { { map = instance map ID, name = English name, gfa = { GroupFinderActivity IDs },
--     min, max = levels, sizes = { group sizes }, raid = true for a raid, world = the open world's raid
--     bosses, floors = { its floors in Maps.lua }, quests = { quest IDs (Quests.lua) },
--     bosses = { { name, enc = DungeonEncounter ID, lang = the language of name where it isn't English
--     (a hotfix's), npc = { creature IDs }, look = its portrait (a CreatureDisplayInfo ID), rare = a rare
--     creature, chest = a chest, trash = the trash's own drops, shared = loot two or more of its bosses
--     drop, inShared = all its loot is in the shared loot, seen = loot windows looked at,
--     loot = { item, chance, ... }, lib = its library record } }, lib = its library record } }
--   chance in percent: > 0 as players saw it drop in WoW Forever (EG Link), 0 not known.
-- Each record holds its library record (lib) and reads the fields it doesn't set itself from it (a
-- metatable): the same data isn't in memory twice when another addon loads the library too. A boss's
-- loot is the library's own table until the addon changes it (ns.WritableLoot copies it first): the
-- library's records are read, never changed. The bosses are sorted as Order.lua says.
-- It runs again at login when an addon loaded later brought a newer copy of the library, whose data
-- then wins, and fires "Instances" for what holds the records it replaced; then it lets the extras
-- go (their floors and quests stay with the records).

local _, ns = ...

ns.Instances = ns.Instances or {}

local ipairs, max, tinsert, unpack = ipairs, math.max, table.insert, unpack
local wipe = wipe or function(t)
	for k in pairs(t) do
		t[k] = nil
	end
	return t
end

local NONE = {}
local KINDS = { rare = true, chest = true, trash = true, shared = true }

-- the views' fields of a boss and an instance, by the library record's names (rare, chest, trash and
-- shared: its kind; raid and world: the instance's)
local BOSS_FIELDS = {
	name = "name", gameName = "gameName", enc = "encounter", lang = "lang", npc = "creatures", look = "portrait", seen = "seen",
	inShared = "inShared", loot = "loot",
}
local BossMeta = {
	__index = function(boss, key)
		local rec = rawget(boss, "lib")
		local field = BOSS_FIELDS[key]
		if field then
			return rec[field]
		elseif KINDS[key] then
			return rec.kind == key or nil
		end
	end,
}
local INSTANCE_FIELDS = { map = "map", name = "name", gfa = "lfg", min = "minLevel", max = "maxLevel", sizes = "sizes" }
local InstanceMeta = {
	__index = function(inst, key)
		local rec = rawget(inst, "lib")
		local field = INSTANCE_FIELDS[key]
		if field then
			return rec[field] or (key == "gfa" or key == "sizes") and NONE or nil
		elseif key == "raid" or key == "world" then
			return rec.kind == key or nil
		elseif key == "quests" then
			return NONE
		end
	end,
}

function ns.LootLibrary()
	return LibStub and LibStub("LibForeverLoot-1.0", true)
end

-- A boss's loot the addon may change: the library's table is copied the first time.
function ns.WritableLoot(boss)
	local loot = boss.loot
	if boss.lib and loot == boss.lib.loot then
		loot = { unpack(loot) }
		boss.loot = loot
	end
	return loot
end

-- a library record's key in the extras (tools/instances.py's record_key)
local function RecordKey(rec)
	if rec.encounter then
		return rec.encounter
	elseif rec.kind == "shared" or rec.kind == "trash" then
		return rec.kind
	elseif rec.creatures and rec.creatures[1] then
		return "n" .. rec.creatures[1]
	elseif rec.objects and rec.objects[1] then
		return "o" .. rec.objects[1]
	end
	return rec.name
end

local function Quality(item)
	local q = ns.ItemQuality and ns.ItemQuality[item]
	return q and q ~= 0 and q or 2
end

-- whether an item goes before another in the data's order: the best quality first (2 where not
-- known), then the likelier, then by ID
local function Before(item, chance, other, otherChance)
	local q, oq = Quality(item), Quality(other)
	if q ~= oq then
		return q > oq
	elseif chance ~= otherChance then
		return chance > otherChance
	end
	return item < other
end

-- An item into a loot list, before the first entry it goes before; nothing if it's there already.
-- The other entries keep their order.
local function Insert(loot, item, chance)
	local at
	for i = 1, #loot, 2 do
		if loot[i] == item then
			return
		end
		if not at and Before(item, chance, loot[i], loot[i + 1]) then
			at = i
		end
	end
	at = at or #loot + 1
	tinsert(loot, at, chance)
	tinsert(loot, at, item)
end

-- The items the extras show once, in the shared loot: off the instance's other records (the best of
-- their chances, else the extras'), into its shared record (made when the library has none).
local function MoveToShared(bosses, move)
	local stored = {}
	for i = 1, #move, 2 do
		stored[move[i]] = move[i + 1]
	end
	local best, shared = {}, nil
	for _, boss in ipairs(bosses) do
		if boss.shared then
			shared = boss
		else
			local loot, hit = boss.loot, false
			for i = 1, #loot, 2 do
				if stored[loot[i]] then
					hit = true
					break
				end
			end
			if hit then
				local kept = {}
				for i = 1, #loot, 2 do
					local item, chance = loot[i], loot[i + 1]
					if stored[item] then
						best[item] = max(best[item] or 0, chance)
					else
						kept[#kept + 1] = item
						kept[#kept + 1] = chance
					end
				end
				if #kept == 0 and not boss.trash then
					boss.inShared = true
				end
				boss.loot = kept
			end
		end
	end
	if not shared then
		shared = { name = "Shared", shared = true, loot = {} }
		bosses[#bosses + 1] = shared
	end
	local loot = ns.WritableLoot(shared)
	for i = 1, #move, 2 do
		local item = move[i]
		Insert(loot, item, max(best[item] or 0, move[i + 1]))
	end
end

local function Instance(rec, extra)
	local bosses = {}
	local inst = setmetatable({ lib = rec, bosses = bosses, floors = extra.floors, quests = extra.quests }, InstanceMeta)
	for i, b in ipairs(rec.bosses) do
		bosses[i] = setmetatable({ lib = b }, BossMeta)
	end
	if extra.shared then
		MoveToShared(bosses, extra.shared)
	end
	local looks, drops, adds = extra.look or NONE, extra.drop or NONE, extra.loot or NONE
	for _, boss in ipairs(bosses) do
		local key = boss.lib and RecordKey(boss.lib) or "shared"
		if looks[key] then
			boss.look = looks[key]
		end
		local drop = drops[key]
		if drop then
			local gone = {}
			for _, item in ipairs(drop) do
				gone[item] = true
			end
			local loot, kept = boss.loot, {}
			for i = 1, #loot, 2 do
				if not gone[loot[i]] then
					kept[#kept + 1] = loot[i]
					kept[#kept + 1] = loot[i + 1]
				end
			end
			boss.loot = kept
		end
		local add = adds[key]
		if add then
			local loot = ns.WritableLoot(boss)
			for i = 1, #add, 2 do
				Insert(loot, add[i], add[i + 1])
			end
		end
		-- (a list the addon made, as long as its items: one that grew keeps room for as many again)
		local loot = rawget(boss, "loot")
		if loot then
			boss.loot = { unpack(loot) }
		end
	end
	if ns.OrderBosses then
		ns.OrderBosses(inst, ns.BossOrder and ns.BossOrder[inst.name])
	end
	return inst
end

local filledFrom

local function Fill()
	local lib = ns.LootLibrary()
	-- (a newer copy loaded since gives a list of its own)
	local instances = lib and lib:GetInstances()
	if not instances or instances == filledFrom then
		return false
	end
	filledFrom = instances
	local extras = ns.InstanceExtras or NONE
	local list = wipe(ns.Instances)
	for _, rec in ipairs(instances) do
		local lfg = rec.lfg and rec.lfg[1] or 0
		list[#list + 1] = Instance(rec, extras[rec.map .. ":" .. lfg] or NONE)
	end
	-- Older library releases list Mor Grayhoof in Upper Spire. The brazier
	-- summons him in Voone's room in Lower Spire. Move only our view.
	local lower, upper
	for _, inst in ipairs(list) do
		if inst.map == 229 and inst.lib.lfg then
			if inst.lib.lfg[1] == 812 then lower = inst end
			if inst.lib.lfg[1] == 837 then upper = inst end
		end
	end
	if lower and upper then
		for i, boss in ipairs(upper.bosses) do
			if boss.enc == 3761 then
				local index = #lower.bosses
				for j, other in ipairs(lower.bosses) do
					if other.name == "War Master Voone" then index = j end
				end
				table.insert(lower.bosses, index + 1, table.remove(upper.bosses, i))
				break
			end
		end
	end
	ns.LootVersion = lib.version
	return true
end

Fill()

ns.On("Login", function()
	if Fill() then
		ns.Fire("Instances")
	end
	-- (the addons that load at login have: what the extras add is in the records now, their floors
	-- and quests with them)
	ns.InstanceExtras = nil
end)
