-- Compares two builds of Data/Instances.lua (the committed one and a new one) for the daily data
-- workflow (.github/workflows/raid-loot.yml):
--
--   stdout: the items the raids' bosses drop in the new build that they didn't in the old one, as
--           markdown lines for CHANGELOG.md; empty when there are none. Chances that only moved
--           and the rest of the dungeons don't count.
--   stderr: what the new build lost: an instance, or a boss from an instance (moved to another
--           wing, say). The workflow commits nothing then: a build that differs like that wants
--           a look first (its sources aren't the ones the committed data came from).
--
--   lua5.1 tools/new_loot.lua <old Instances.lua> <new Instances.lua> [Items.lua, for the names]

local oldPath, newPath, itemsPath = arg[1], arg[2], arg[3]
if not (oldPath and newPath) then
	io.stderr:write("usage: lua5.1 tools/new_loot.lua <old Instances.lua> <new Instances.lua> [Items.lua]\n")
	os.exit(2)
end

local function Load(path)
	local ns = {}
	local chunk = assert(loadfile(path))
	chunk("dLootTable", ns)
	return ns
end

local old, new = Load(oldPath).Instances, Load(newPath).Instances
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

-- what the new build lost
for _, inst in ipairs(old) do
	local now = newInstances[InstanceKey(inst)]
	if not now then
		io.stderr:write(("instance gone: %s (map %d)\n"):format(inst.name, inst.map))
	else
		local bosses = Index(now.bosses, BossKey)
		for _, boss in ipairs(inst.bosses) do
			if not bosses[BossKey(boss)] then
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
				if not had[id] and boss.loot[i + 1] > 0 then
					added[#added + 1] = names[id] and ("%s (%d)"):format(names[id], id) or ("item %d"):format(id)
				end
			end
			if #added > 0 then
				io.write(("- **%s**, %s: %s\n"):format(inst.name, BossLabel(boss), table.concat(added, ", ")))
			end
		end
	end
end
