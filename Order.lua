-- Each dungeon's bosses in the order they're usually killed (Data/BossOrder.lua, from AtlasLoot
-- Forever's lists), first to last: down the boss list, in the map's numbers, for the boss the window
-- opens at. A boss the order doesn't name keeps its place after the boss before it; the shared loot,
-- trash and rares stay at the end, as they were. Instances.lua sorts each instance with it as it makes
-- them from LibForeverLoot's records. The raids have no order here: the library lists their bosses in the
-- order they're fought.

local _, ns = ...

local function Extra(boss)
	return boss.shared or boss.trash or boss.rare
end

function ns.OrderBosses(inst, order)
	if not (inst and inst.bosses and order) then
		return
	end
	local rank = {}
	for i, name in ipairs(order) do
		rank[name] = i
	end
	local out, runs, tail, run = {}, {}, {}, nil
	for _, boss in ipairs(inst.bosses) do
		if Extra(boss) then
			tail[#tail + 1] = boss
		elseif rank[boss.name] then
			run = { rank = rank[boss.name], boss }
			runs[#runs + 1] = run
		elseif run then
			run[#run + 1] = boss
		else
			out[#out + 1] = boss
		end
	end
	table.sort(runs, function(a, b)
		return a.rank < b.rank
	end)
	for _, r in ipairs(runs) do
		for _, boss in ipairs(r) do
			out[#out + 1] = boss
		end
	end
	for _, boss in ipairs(tail) do
		out[#out + 1] = boss
	end
	-- (in place: the list's table is the one the views hold)
	for i, boss in ipairs(out) do
		inst.bosses[i] = boss
	end
end
