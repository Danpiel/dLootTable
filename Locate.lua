-- Where the player is, for the window to open at: the dungeon or raid they're in (its wing) and the
-- boss nearest them. Inside an instance the game gives no position, so "nearest" is what it can tell:
--   1. one of its bosses in sight: the target, the mouseover, the focus, a boss frame, a nameplate
--      (nameplates are what's within some 40 yards);
--   2. else the first boss, in the order they're killed (Order.lua), not killed this visit, on the
--      player's floor;
--   3. else the first one not killed (every one killed: the first).
-- The wing (Scarlet Monastery's four share one map): the group finder's dungeon the game says the
-- player is in (WoW Forever's Blackrock Spire and Dire Maul), else the wing of a boss in sight, else
-- the wing whose floors hold the player's floor, else the wing last opened there, else the first.
-- The window opens there when it opens without a tab of its own to show (the setting "openHere").

local _, ns = ...

local Locate = { killed = {} }
ns.Locate = Locate

-- WoW Forever's group finder dungeons (GetInstanceInfo's lfgDungeonID) of wings that share a map, as
-- OpenMap reads them.
local LFG_WINGS = {
	[31] = "Lower Blackrock Spire",
	[43] = "Upper Blackrock Spire",
	[33] = "Dire Maul (East)",
	[35] = "Dire Maul (West)",
	[37] = "Dire Maul (North)",
}
local UNITS = { "target", "mouseover", "focus", "boss1", "boss2", "boss3", "boss4", "boss5" }
local CLOSE = { target = true, mouseover = true } -- (these even dead: the boss just killed, to loot)
local FORGET = 30 * 60 -- (kills older than this, out of the instance meanwhile: another visit)

local function Call(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local result = { pcall(fn, ...) }
	if result[1] then
		return unpack(result, 2, 11)
	end
end

-- The creature ID in a unit's GUID ("Creature-0-server-instance-zone-ID-spawn").
local function NpcID(unit)
	local ok, id = pcall(function()
		local guid = UnitGUID(unit)
		if type(guid) ~= "string" then
			return nil
		end
		local kind, npc = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
		if kind == "Creature" or kind == "Vehicle" then
			return tonumber(npc)
		end
	end)
	return ok and id or nil
end

local function IsBoss(boss)
	return not (boss.shared or boss.trash)
end

-- The instance the player is in: its map ID and the group finder's dungeon; nil out of one.
local function InstanceHere()
	if not Call(IsInInstance) then
		return nil
	end
	local _, _, _, _, _, _, _, map, _, lfg = Call(GetInstanceInfo)
	map = tonumber(map)
	if map and map ~= 0 then
		return map, tonumber(lfg)
	end
end
Locate.InstanceHere = InstanceHere

-- Our instances (wings) on map.
local function Wings(map)
	local wings = {}
	for _, inst in ipairs(ns.Instances or {}) do
		if inst.map == map and not inst.world then
			wings[#wings + 1] = inst
		end
	end
	return wings
end

-- A boss of wings in sight: its wing and the boss.
local function BossInSight(wings)
	local byNpc = {}
	for _, inst in ipairs(wings) do
		for _, boss in ipairs(inst.bosses) do
			if IsBoss(boss) and boss.npc then
				for _, id in ipairs(boss.npc) do
					byNpc[id] = byNpc[id] or { inst, boss }
				end
			end
		end
	end
	local units = {}
	for _, unit in ipairs(UNITS) do
		units[#units + 1] = unit
	end
	local plates = C_NamePlate and Call(C_NamePlate.GetNamePlates)
	if type(plates) == "table" then
		for _, plate in ipairs(plates) do
			local unit = type(plate) == "table" and (plate.namePlateUnitToken or plate.UnitFrame and plate.UnitFrame.unit)
			if type(unit) == "string" then
				units[#units + 1] = unit
			end
		end
	end
	for _, unit in ipairs(units) do
		local id = NpcID(unit)
		local hit = id and byNpc[id]
		if hit and (CLOSE[unit] or not Call(UnitIsDead, unit)) then
			return hit[1], hit[2]
		end
	end
end

-- The player's floor of the dungeon: its place among its map's floors (Data/Maps.lua's, Blizzard's
-- floors in their order); nil where the game doesn't say.
local function Floor(map)
	local floors = ns.DungeonMaps and ns.DungeonMaps[map]
	if not floors or not C_Map then
		return nil
	end
	local here = Call(C_Map.GetBestMapForUnit, "player")
	if type(here) ~= "number" then
		return nil
	end
	if #floors == 1 then
		return 1
	end
	local group = Call(C_Map.GetMapGroupID, here)
	local members = group and Call(C_Map.GetMapGroupMembersInfo, group)
	if type(members) ~= "table" or #members ~= #floors then
		return nil
	end
	-- (by name where the client's names are ours, else by place)
	for i, member in ipairs(members) do
		if member.mapID == here and member.name == floors[i].name then
			return i
		end
	end
	local sorted = {}
	for i, member in ipairs(members) do
		sorted[i] = member
	end
	table.sort(sorted, function(a, b)
		return (a.relativeHeightIndex or 0) < (b.relativeHeightIndex or 0)
	end)
	for i, member in ipairs(sorted) do
		if member.mapID == here then
			return i
		end
	end
end
Locate.Floor = Floor

local function Has(list, value)
	for _, v in ipairs(list or {}) do
		if v == value then
			return true
		end
	end
	return false
end

-- The first boss of inst not killed this visit: on floor where it's known, else anywhere.
function Locate:NextBoss(inst, floor)
	local places = ns.BossPlaces and ns.BossPlaces[inst.map] or {}
	local first
	for _, boss in ipairs(inst.bosses) do
		if IsBoss(boss) and not (boss.enc and self.killed[boss.enc]) then
			first = first or boss
			local place = ns.BossPlace(places, boss)
			if floor and place and place[1] == floor then
				return boss
			end
		end
	end
	return first or inst.bosses[1]
end

-- Where the player is: the tab ("dungeons" or "raids"), the instance's key and the boss; nil out of
-- every instance the window knows.
function Locate:Here()
	local map, lfg = InstanceHere()
	local wings = map and Wings(map)
	if not wings or #wings == 0 then
		return nil
	end
	local seen, boss = BossInSight(wings)
	local floor = Floor(map)
	local wing
	local name = lfg and LFG_WINGS[lfg]
	for _, inst in ipairs(wings) do
		if inst.name == name then
			wing = inst
		end
	end
	wing = wing or seen
	if not wing and floor then
		for _, inst in ipairs(wings) do
			if Has(inst.floors, floor) then
				wing = inst
				break
			end
		end
	end
	if not wing and ns.db and ns.db.selected then
		for _, inst in ipairs(wings) do
			local key = ns.InstanceKey(inst)
			if ns.db.selected.dungeons == key or ns.db.selected.raids == key then
				wing = inst
			end
		end
	end
	wing = wing or wings[1]
	if seen ~= wing then
		boss = nil
	end
	boss = boss or self:NextBoss(wing, floor)
	return wing.raid and "raids" or "dungeons", ns.InstanceKey(wing), boss
end

-- The window at the dungeon the player is in, at its nearest boss; false where it isn't one.
function ns.Browser:OpenHere()
	if ns.db.openHere == false then
		return false
	end
	local tab, key, boss = Locate:Here()
	if not tab then
		return false
	end
	self:Open(tab, key, boss)
	return true
end

-- The bosses killed this visit (the group finder's encounters): forgotten in another instance, or
-- after a while out of this one.
local events = CreateFrame("Frame")
events:RegisterEvent("ENCOUNTER_END")
events:RegisterEvent("BOSS_KILL")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function(_, event, id, _, _, _, success)
	local now = GetTime and GetTime() or 0
	if event == "PLAYER_ENTERING_WORLD" then
		local map = InstanceHere()
		if map and (map ~= Locate.map or now - (Locate.seen or now) > FORGET) then
			wipe(Locate.killed)
		end
		if map then
			Locate.map = map
		end
		Locate.seen = now
	elseif (event == "ENCOUNTER_END" and success == 1) or event == "BOSS_KILL" then
		if type(id) == "number" then
			Locate.killed[id] = true
		end
		Locate.seen = now
	end
end)
