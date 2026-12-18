-- The loot the player sees from bosses, kept in dLootTableDB.drops: a boss the data has little or
-- nothing for (the new raids, whose loot nobody has published yet) fills in as the player raids.
--
--   drops[key] = { w = loot windows looked at, i = { [item] = times seen } }, key the boss's
--   encounter ID (or "n<creature>" for one without); bossNpc[creature] = encounter, as the game's
--   boss frames showed it during the encounter (the data lacks most new bosses' creatures).
--
-- A loot window counts once per corpse (its GUID); a chest counts for the boss killed a moment
-- before it when that boss has no creature to loot. What the data lacks is added to the boss's loot,
-- its chance as the player saw it; the views mark it as the player's own.

local _, ns = ...

local Drops = {}
ns.Drops = Drops

local CHEST_AFTER = 120   -- seconds after a kill its chest still counts for it
local LOOTED_KEEP = 7200  -- seconds a looted corpse's GUID is remembered (a /reload mid-raid)

local byNpc, byEnc     -- the data's bosses by creature and by encounter
local engaged          -- the encounter being fought: { enc = ID }
local lastKill         -- { enc = ID, t = time() }

local function Index()
	if byNpc then
		return
	end
	byNpc, byEnc = {}, {}
	for _, inst in ipairs(ns.Instances) do
		for _, boss in ipairs(inst.bosses) do
			if not boss.trash and not boss.shared then
				if boss.enc then
					byEnc[boss.enc] = boss
				end
				for _, npc in ipairs(boss.npc or {}) do
					byNpc[npc] = byNpc[npc] or boss
				end
			end
		end
	end
end

local function Key(boss)
	return boss.enc or (boss.npc and boss.npc[1] and ("n" .. boss.npc[1]))
end

-- "Creature-0-1-2-3-<npc>-<spawn>": the kind and the ID (nothing for a secret one: a boss frame's
-- unit in a fight)
local function ParseGUID(guid)
	if type(guid) ~= "string" or ns.Secret(guid) then
		return
	end
	local kind, _, _, _, _, id = strsplit("-", guid)
	return kind, tonumber(id)
end

-- The boss a loot source is, by its creature (the data's, or one the boss frames showed).
function Drops.BossOf(guid, now)
	Index()
	local kind, id = ParseGUID(guid)
	if not id then
		return
	end
	if kind == "Creature" or kind == "Vehicle" then
		local boss = byNpc[id]
		if boss then
			return boss
		end
		local enc = ns.db.bossNpc[id]
		return enc and byEnc[enc]
	elseif kind == "GameObject" and lastKill and now - lastKill.t <= CHEST_AFTER then
		local boss = byEnc[lastKill.enc]
		-- (only a boss with no creature of its own: a herb or a vein beside a boss isn't its loot)
		if boss and not (boss.npc and boss.npc[1]) then
			return boss
		end
	end
end

-- One loot window: each corpse or chest in it counted once.
function Drops.Record(slots, now)
	local db = ns.db
	local sources = {}
	for _, slot in ipairs(slots) do
		for _, guid in ipairs(slot.guids) do
			local list = sources[guid]
			if not list then
				list = {}
				sources[guid] = list
			end
			if slot.item and (slot.quality or 0) >= (slot.chest and 2 or 0) then
				list[#list + 1] = slot.item
			end
		end
	end
	local changed = false
	for guid, items in pairs(sources) do
		local kind = ParseGUID(guid)
		local boss = not db.looted[guid] and Drops.BossOf(guid, now)
		if boss and (kind ~= "GameObject" or #items > 0) then
			db.looted[guid] = now
			local key = Key(boss)
			local rec = db.drops[key]
			if not rec then
				rec = { w = 0, i = {} }
				db.drops[key] = rec
			end
			rec.w = rec.w + 1
			local once = {}
			for _, item in ipairs(items) do
				if not once[item] then
					once[item] = true
					rec.i[item] = (rec.i[item] or 0) + 1
				end
			end
			changed = true
		end
	end
	if changed then
		Drops.Merge()
	end
	return changed
end

-- What the player saw that the data lacks, onto the bosses' loot (again from the data's each time).
function Drops.Merge()
	Index()
	local drops = ns.db and ns.db.drops or {}
	for _, inst in ipairs(ns.Instances) do
		-- (the wing's shared loot: a boss dropping one of those is the data's, not the player's own find)
		local shared = {}
		for _, boss in ipairs(inst.bosses) do
			if boss.shared then
				for i = 1, #boss.loot, 2 do
					shared[boss.loot[i]] = true
				end
			end
		end
		for _, boss in ipairs(inst.bosses) do
			if boss.dataLoot then
				for i = #boss.loot, boss.dataLoot + 1, -1 do
					boss.loot[i] = nil
				end
			end
			boss.own, boss.ownSeen = nil, nil
			local rec = not boss.trash and not boss.shared and drops[Key(boss) or false]
			if rec then
				boss.dataLoot = boss.dataLoot or #boss.loot
				local have = setmetatable({}, { __index = shared })
				for i = 1, boss.dataLoot, 2 do
					have[boss.loot[i]] = true
				end
				local new = {}
				for item, count in pairs(rec.i) do
					if not have[item] then
						new[#new + 1] = item
					end
				end
				table.sort(new, function(a, b)
					if rec.i[a] ~= rec.i[b] then
						return rec.i[a] > rec.i[b]
					end
					return a < b
				end)
				if #new > 0 then
					boss.own = {}
					boss.ownSeen = rec.w
					-- (the addon's copy: the library's loot table stays as it is)
					local loot = ns.WritableLoot(boss)
					for _, item in ipairs(new) do
						local chance = rec.w > 0 and math.floor(rec.i[item] / rec.w * 1000 + 0.5) / 10 or 0
						loot[#loot + 1] = item
						loot[#loot + 1] = math.min(chance, 100)
						boss.own[item] = true
					end
				end
			end
		end
	end
	ns.Fire("Drops")
	ns.SoonRefresh()
end

------------------------------------------------------------------------
-- The game's events
------------------------------------------------------------------------

local function BossUnits()
	if not engaged then
		return
	end
	for i = 1, 8 do
		local kind, id = ParseGUID(UnitGUID("boss" .. i))
		if (kind == "Creature" or kind == "Vehicle") and id then
			ns.db.bossNpc[id] = engaged.enc
		end
	end
end

local function LootSlots()
	local slots = {}
	local count = GetNumLootItems and GetNumLootItems() or 0
	for slot = 1, count do
		local link = GetLootSlotLink and GetLootSlotLink(slot)
		local item = link and tonumber(link:match("item:(%d+)"))
		local _, _, _, _, quality = GetLootSlotInfo(slot)
		local s = { item = item, quality = quality, guids = {} }
		local sources = GetLootSourceInfo and { GetLootSourceInfo(slot) } or {}
		for i = 1, #sources, 2 do
			-- (a secret source can't be a table's key or be read: it is left out)
			if not ns.Secret(sources[i]) then
				s.guids[#s.guids + 1] = sources[i]
				if ParseGUID(sources[i]) == "GameObject" then
					s.chest = true
				end
			end
		end
		slots[#slots + 1] = s
	end
	return slots
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
	if not ns.db then
		return
	end
	if event == "ENCOUNTER_START" then
		engaged = { enc = (...) }
		BossUnits()
	elseif event == "INSTANCE_ENCOUNTER_ENGAGE_UNIT" then
		BossUnits()
	elseif event == "ENCOUNTER_END" then
		local enc, _, _, _, success = ...
		BossUnits()
		engaged = nil
		if success == 1 or success == true then
			lastKill = { enc = enc, t = time() }
		end
	elseif event == "LOOT_OPENED" then
		Drops.Record(LootSlots(), time())
	end
end)

-- (the bosses made again from a newer copy of LibForeverLoot, at login: indexed and merged again)
ns.On("Instances", function()
	byNpc, byEnc = nil, nil
	if ns.db and ns.db.drops then
		Drops.Merge()
	end
end)

ns.On("Loaded", function()
	local db = ns.db
	db.drops = type(db.drops) == "table" and db.drops or {}
	db.bossNpc = type(db.bossNpc) == "table" and db.bossNpc or {}
	db.looted = type(db.looted) == "table" and db.looted or {}
	local now = time()
	for guid, t in pairs(db.looted) do
		if now - t > LOOTED_KEEP then
			db.looted[guid] = nil
		end
	end
	for _, event in ipairs({ "ENCOUNTER_START", "ENCOUNTER_END", "INSTANCE_ENCOUNTER_ENGAGE_UNIT", "LOOT_OPENED" }) do
		pcall(frame.RegisterEvent, frame, event)
	end
	Drops.Merge()
end)
