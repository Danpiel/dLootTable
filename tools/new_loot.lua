-- Compares the dungeons' loot of two builds for the workflow that releases new library data
-- (.github/workflows/raid-loot.yml): the one the last release shipped and LibForeverLoot's newest.
-- Each is a Data/Instances.lua: LibForeverLoot's (lib.instances), or dLootTable's own from a release
-- before its loot came from the library (ns.Instances).
--
--   stdout: the items the raids' bosses have in the new build that they hadn't in the old one, their
--           chances known or not, as markdown lines for CHANGELOG.md; empty when there are none.
--           Chances that only moved and the rest of the dungeons don't count.
--   stderr: what the new build lost of the raids: a raid, or a boss from one. The workflow releases
--           nothing then: a build that differs like that wants a look first. A raid's shared loot is
--           no loss when all of it is on the raid's bosses now. (The dungeons' losses
--           LibForeverLoot's own workflow stops on; their shared loot differs from the addon's own
--           data of the releases before the library, which QuestieDB's traces made.)
--
--   lua5.1 tools/new_loot.lua <old Instances.lua> <new Instances.lua> [Items.lua, for the names]

local oldPath, newPath, itemsPath = arg[1], arg[2], arg[3]
if not (oldPath and newPath) then
	io.stderr:write("usage: lua5.1 tools/new_loot.lua <old Instances.lua> <new Instances.lua> [Items.lua]\n")
	os.exit(2)
end

-- a data file run as the game would: what it puts in the addon's ns, and in LibForeverLoot's lib
local function Load(path)
	local ns, lib = {}, { loading = true }
	local chunk = assert(loadfile(path))
	setfenv(chunk, setmetatable({ LibStub = function()
		return lib
	end }, { __index = _G }))
	chunk("dLootTable", ns)
	return ns, lib
end

-- the instances of a Data/Instances.lua, as the addon's records were before the library (LibForeverLoot's
-- records turned into them)
local function Instances(path)
	local ns, lib = Load(path)
	if ns.Instances then
		return ns.Instances
	end
	local out = {}
	for _, inst in ipairs(lib.instances or {}) do
		local rec = { map = inst.map, name = inst.name, raid = inst.kind == "raid", world = inst.kind == "world", bosses = {} }
		for i, b in ipairs(inst.bosses) do
			rec.bosses[i] = {
				name = b.name, enc = b.encounter, loot = b.loot,
				rare = b.kind == "rare", trash = b.kind == "trash", shared = b.kind == "shared",
			}
		end
		out[#out + 1] = rec
	end
	return out
end

local old, new = Instances(oldPath), Instances(newPath)
local names = itemsPath and Load(itemsPath).ItemNames or {}

local function InstanceKey(inst)
	return inst.map .. ":" .. inst.name
end

local function BossKey(boss)
	if boss.enc then
		return "enc:" .. boss.enc
	end
	return (boss.trash and "trash:" or boss.shared and "shared:" or boss.rare and "rare:" or "") .. tostring(boss.name)
end

local function BossLabel(boss)
	if boss.trash then
		return "trash"
	elseif boss.shared then
		return "shared loot"
	end
	return tostring(boss.name)
end

local function Index(list, key)
	local index = {}
	for _, v in ipairs(list or {}) do
		index[key(v)] = v
	end
	return index
end

local function Items(boss)
	local items = {}
	local loot = boss and boss.loot or {}
	for i = 1, #loot, 2 do
		items[loot[i]] = true
	end
	return items
end

local oldInstances = Index(old, InstanceKey)
local newInstances = Index(new, InstanceKey)

-- whether every item of a list is on another list of the instance: the shared loot, once a source says
-- whose each item is
local function Moved(boss, inst)
	local now = {}
	for _, b in ipairs(inst.bosses) do
		for id in pairs(Items(b)) do
			now[id] = true
		end
	end
	for id in pairs(Items(boss)) do
		if not now[id] then
			return false
		end
	end
	return true
end

-- what the new build lost of the raids
for _, inst in ipairs(old) do
	local now = newInstances[InstanceKey(inst)]
	if not (inst.raid or inst.world) then
		-- (the dungeons: see above)
	elseif not now then
		io.stderr:write(("instance gone: %s (map %d)\n"):format(inst.name, inst.map))
	else
		local bosses = Index(now.bosses, BossKey)
		for _, boss in ipairs(inst.bosses) do
			if not bosses[BossKey(boss)] and not (boss.shared and Moved(boss, now)) then
				io.stderr:write(("boss gone from %s: %s\n"):format(inst.name, BossLabel(boss)))
			end
		end
	end
end

-- the raids' new loot
for _, inst in ipairs(new) do
	if inst.raid or inst.world then
		local before = oldInstances[InstanceKey(inst)]
		local bosses = Index(before and before.bosses, BossKey)
		for _, boss in ipairs(inst.bosses) do
			local had = Items(bosses[BossKey(boss)])
			local added = {}
			for i = 1, #boss.loot, 2 do
				local id = boss.loot[i]
				if not had[id] then
					added[#added + 1] = names[id] and ("%s (%d)"):format(names[id], id) or ("item %d"):format(id)
				end
			end
			if #added > 0 then
				io.write(("- **%s**, %s: %s\n"):format(inst.name, BossLabel(boss), table.concat(added, ", ")))
			end
		end
	end
end
