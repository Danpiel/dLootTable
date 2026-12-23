#!/usr/bin/env python3
# Checks a library's dataset (an export of tools/build_data.py, as LibForeverLoot, LibForeverProfessions,
# LibForeverFactions and LibForeverQuests ship it in dataset/*.json), or dLootTable's own data (Data/*.lua, kind addon:
# give the addon's folder), against Blizzard's own data for the client build the data names:
#   - the WoW Forever client's tables (wago.tools' CSVs, as tools/sources.py's Wago reads them);
#   - the server's hotfixes (tools/hotfixes.json: the items, encounters and reagents of raidbots'
#     verified DBCache.bin, tools/read_hotfixes.py).
# It reads the finished data, not the build's sources, so it also catches what the build got wrong.
#
# Checked: every item exists (the Item table or a hotfix) with the game's name and quality; dungeons:
# their map, group-finder activities and encounters (and those encounters' map), names in every
# language; professions: the skill line, each recipe's spell and its place under the profession,
# yellow and grey skill, reagents, the item made, the recipe item teaching that spell and the skill it
# asks, an enchantment's ID (the recipe's or item's spell puts it on) and its SpellItemEnchantment
# effects (their amounts come from the same tables and stay unchecked); factions: name, parent,
# description, starting reputation by race, and what each reward asks (MinFactionID, MinReputation).
# quests: the zones, categories (QuestSort) and their names, the maps, races and spells they name, and the
# items they give, ask for and start from.
# dLootTable's data, besides: what it adds to LibForeverLoot's dungeons (Data/Instances.lua: their
# maps, group-finder activities and encounters, the items and portraits; a release before the loot
# came from the library: the dungeons' levels, group sizes and raids, the bosses' portraits), the
# level and classes each item asks, the item sets' pieces and bonuses, the PvP ranks' rewards, the
# battlegrounds, the holidays and their items, the items quests give and ask for. The client has no table of creatures, objects or quests: those stay unchecked.
#
# A problem is "missing" (an ID the game hasn't) or "differs" (a value the game has otherwise). With
# --baseline (the data the last release shipped: a dataset, or an addon's folder), the problems that one
# had too are known: listed, but only new ones fail the run (exit 4), so a release stops before it ships
# something the game contradicts. --allow-new reports them without failing.
#
# usage: python3 tools/verify_export.py loot|professions|factions|quests <dataset.json> [--cache cache]
#            [--hotfixes tools/hotfixes.json] [--baseline old.json] [--report report.md] [--allow-new]
#        python3 tools/verify_export.py addon <dLootTable's folder> [--baseline <the last release's folder>] ...
import argparse
import collections
import glob
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from read_hotfixes import ITEM_FIELDS  # noqa: E402
from sources import Wago  # noqa: E402

SHOWN = 60    # problems listed in the report, of each group


class Blizzard:
    """Blizzard's own data for one WoW Forever build: the client's tables and the server's hotfixes."""

    def __init__(self, cache, build, hotfixes):
        self.w = Wago(cache, build)
        hot = {}
        if hotfixes and os.path.exists(hotfixes):
            with open(hotfixes, encoding="utf-8") as f:
                hot = json.load(f)
        names = [n for n, _, _ in ITEM_FIELDS]
        self.hot_items = {int(k): dict(zip(names, v)) for k, v in hot.get("ItemSparse", {}).items()}
        self.hot_enc_loc = {loc: {int(r["ID"]): r for r in rows} for loc, rows in hot.get("DungeonEncounter", {}).items()}
        self.hot_enc = self.hot_enc_loc.get("enUS", {})
        self.hot_reagents = {int(k): v for k, v in hot.get("SpellReagents", {}).items()}
        self._memo = {}

    def memo(self, key, make):
        if key not in self._memo:
            self._memo[key] = make()
        return self._memo[key]

    def by_id(self, table, locale=None):
        return self.memo(("by_id", table, locale), lambda: self.w.by_id(table, locale))

    def by(self, table, field):
        """the table's rows grouped by a field"""
        def make():
            out = collections.defaultdict(list)
            for r in self.w.rows(table):
                out[int(r[field])].append(r)
            return out
        return self.memo(("by", table, field), make)

    def localized(self, table, locale, field):
        """{ID: the field in that language}, empty when wago.tools has no such table"""
        def make():
            try:
                return {i: r[field] for i, r in self.w.by_id(table, locale).items()}
            except (OSError, ValueError, SystemExit, KeyError):
                return {}
        return self.memo(("loc", table, locale, field), make)

    # -------------------------------------------------------------- items
    def item_ids(self):
        return self.memo("item_ids", lambda: set(self.by_id("Item")) | set(self.hot_items))

    def item(self, iid):
        """the game's facts of an item, or None when the game hasn't it"""
        if iid not in self.item_ids():
            return None
        s = self.by_id("ItemSparse").get(iid)
        # (None: neither the client's table nor a hotfix says)
        out = {"name": s["Display_lang"] if s else None,
               "quality": int(s["OverallQualityID"]) if s else None,
               "faction": int(s["MinFactionID"]) if s else 0,
               "rep": int(s["MinReputation"]) if s else 0,
               "skill_rank": int(s["RequiredSkillRank"]) if s else 0,
               "level": int(s["RequiredLevel"]) if s else None,
               "classes": int(s["AllowableClass"]) if s else None,
               "pvp": int(s["RequiredPVPRank"]) if s else None,
               "holiday": int(s["RequiredHoliday"]) if s else 0,
               "set": int(s["ItemSet"]) if s else None}
        h = self.hot_items.get(iid)
        if h:
            out.update(quality=h["OverallQualityID"], faction=h["MinFactionID"], rep=h["MinReputation"],
                       level=h["RequiredLevel"], classes=h["AllowableClass"], pvp=h["RequiredPVPRank"],
                       holiday=h["RequiredHoliday"], set=h["ItemSet"])
        return out

    def item_spells(self, iid):
        def make():
            effects = self.by_id("ItemEffect")
            out = collections.defaultdict(set)
            for r in self.w.rows("ItemXItemEffect"):
                e = effects.get(int(r["ItemEffectID"]))
                if e:
                    out[int(r["ItemID"])].add(int(e["SpellID"]))
            return out
        return self.memo("item_spells", make).get(iid, set())

    # -------------------------------------------------------------- reagents
    def reagents(self, sid):
        """what a spell asks for, [[item, count], ...]: the client's SpellReagents rows, a hotfixed one
        in place of the client's of its ID. An item with count 0 is one the spell no longer asks for."""
        def make():
            rows = {i: (int(r["SpellID"]), [[int(r["Reagent_%d" % k]), int(r["ReagentCount_%d" % k])] for k in range(8)])
                    for i, r in self.by_id("SpellReagents").items()}
            for i, hot in self.hot_reagents.items():
                rows[i] = (hot[0], [hot[k:k + 2] for k in range(1, len(hot), 2)]) if hot else (0, [])
            out = collections.defaultdict(list)
            for spell, pairs in rows.values():
                out[spell] += [p for p in pairs if p[0] and p[1]]
            return out
        return self.memo("reagents", make).get(sid, [])

    # -------------------------------------------------------------- encounters
    def encounter(self, eid):
        """the client's DungeonEncounter row, else the hotfixed one (as tools/build_data.py takes them)"""
        return self.by_id("DungeonEncounter").get(eid) or self.hot_enc.get(eid)

    # -------------------------------------------------------------- skill lines
    def profession_of(self, line):
        rows = self.by_id("SkillLine")
        parent = int(rows[line]["ParentSkillLineID"] or 0) if line in rows else 0
        return parent or line

    # -------------------------------------------------------------- races
    def race_bits(self):
        return self.memo("race_bits", lambda: {i: int(r["PlayableRaceBit"]) for i, r in self.by_id("ChrRaces").items()
                                               if int(r["PlayableRaceBit"]) >= 0})


class Problems:
    def __init__(self):
        self.found = {}     # key -> (kind, text)
        self.counts = collections.Counter()

    def missing(self, key, text):
        self.found.setdefault(key, ("missing", text))

    def differs(self, key, text):
        self.found.setdefault(key, ("differs", text))

    def checked(self, what, n=1):
        self.counts[what] += n


def check_item_ref(bz, p, iid, where):
    p.checked("item references")
    if bz.item(iid) is None:
        p.missing("item %d" % iid, "item %d (%s) is not in the game" % (iid, where))


def check_items(bz, p, items):
    for k, it in items.items():
        iid = int(k)
        p.checked("items")
        game = bz.item(iid)
        if game is None:
            p.missing("item %d" % iid, "item %d %r is not in the game" % (iid, it.get("name")))
            continue
        if game["name"] and it.get("name") and it["name"] != game["name"]:
            p.differs("item %d name" % iid, "item %d is called %r here, %r in the game" % (iid, it["name"], game["name"]))
        if game["quality"] is not None and "quality" in it and it["quality"] != game["quality"]:
            p.differs("item %d quality" % iid, "item %d %r: quality %s here, %s in the game"
                      % (iid, it.get("name"), it["quality"], game["quality"]))


def check_names(bz, p, key, what, names, table, field, row_id, also=()):
    """names in the other languages, against the table's; also: (table, field, ID) whose names count too"""
    for loc, name in sorted((names or {}).items()):
        game = bz.localized(table, loc, field).get(row_id)
        p.checked("names in other languages")
        if not game or not name or name == game:
            continue
        if any(name == bz.localized(t, loc, f).get(i) for t, f, i in also):
            continue
        p.differs("%s %s" % (key, loc), "%s: %s name %r here, %r in the game" % (what, loc, name, game))


# ---------------------------------------------------------------------- LibForeverLoot
def check_instance(bz, p, inst):
    """a dungeon's, raid's or wing's map, group-finder activities and names"""
    maps, lfg = bz.by_id("Map"), bz.by_id("GroupFinderActivity")
    m = inst["map"]
    what = "%s (map %d)" % (inst["name"], m)
    p.checked("instances")
    row = maps.get(m)
    # (a wing or part of a dungeon is named as its group-finder activity is: Scarlet Monastery -
    # Graveyard, Lower Blackrock Spire)
    also = [("GroupFinderActivity", f, a) for a in inst.get("lfg", []) for f in ("FullName_lang", "ShortName_lang")]
    if not row:
        p.missing("map %d" % m, "%s: the game has no such map" % what)
    else:
        names = {row["MapName_lang"]} | {lfg[a][f] for a in inst.get("lfg", []) if a in lfg
                                         for f in ("FullName_lang", "ShortName_lang")}
        if inst["name"] not in names:
            p.differs("map %d name" % m, "%s: the game calls it %r" % (what, row["MapName_lang"]))
        check_names(bz, p, "map %d name" % m, what, inst.get("names"), "Map", "MapName_lang", m, also)
    for a in inst.get("lfg", []):
        g = lfg.get(a)
        if not g:
            p.missing("lfg %d" % a, "%s: the game has no group-finder activity %d" % (what, a))
        elif int(g["MapID"]) != m:
            p.differs("lfg %d map" % a, "%s: group-finder activity %d is for map %s" % (what, a, g["MapID"]))


def check_loot(bz, p, d):
    for inst in d["instances"]:
        m = inst["map"]
        check_instance(bz, p, inst)
        for b in inst["bosses"]:
            bwhat = "%s, %s" % (inst["name"], b["name"])
            p.checked("bosses")
            eid = b.get("encounter")
            if eid:
                e = bz.encounter(eid)
                if not e:
                    p.missing("encounter %d" % eid, "%s: the game has no encounter %d" % (bwhat, eid))
                else:
                    if int(e["MapID"]) != m:
                        p.differs("encounter %d map" % eid, "%s: encounter %d is on map %s, not %d" % (bwhat, eid, e["MapID"], m))
                    # (a boss the library names as players call it has the game's own name beside: game_name, game_names)
                    if b.get("game_name", b["name"]) != e["Name_lang"]:
                        p.differs("encounter %d name" % eid, "%s: the game calls encounter %d %r" % (bwhat, eid, e["Name_lang"]))
                    if eid in bz.by_id("DungeonEncounter"):
                        check_names(bz, p, "encounter %d name" % eid, bwhat,
                                    dict(b.get("names") or {}, **b.get("game_names") or {}), "DungeonEncounter", "Name_lang", eid)
            for entry in b.get("loot", []):
                iid = entry[0] if isinstance(entry, list) else entry
                check_item_ref(bz, p, int(iid), bwhat)
    # (where else items drop: the items; the creatures and objects are in no client table)
    for iid in d.get("drops", {}):
        check_item_ref(bz, p, int(iid), "drops")
    # (what PvP gives: the item, and the rank it needs, the game's RequiredPVPRank less 4)
    for k, rec in d.get("pvp", {}).items():
        iid = int(k)
        check_item_ref(bz, p, iid, "PvP")
        game = bz.item(iid)
        if game and game["pvp"] is not None and (rec.get("rank") or 0) != max(game["pvp"] - 4, 0):
            p.differs("item %d PvP rank" % iid, "item %d needs PvP rank %s here, %s in the game"
                      % (iid, rec.get("rank"), max(game["pvp"] - 4, 0) or None))
    check_items(bz, p, d.get("items", {}))


# ---------------------------------------------------------------------- LibForeverProfessions
def check_enchant(bz, p, key, what, spell, rec):
    """an enchantment's ID, as the spell that puts it on names it (SpellEffect 53), and its effects, as the
    game's SpellItemEnchantment row has them"""
    p.checked("enchantments")
    rows = sorted(bz.by("SpellEffect", "SpellID").get(spell, []), key=lambda e: int(e["EffectIndex"]))
    game = [int(e["EffectMiscValue_0"]) for e in rows if e["Effect"] == "53"]
    if rec["enchant"] not in game:
        p.differs("%s enchant" % key, "%s: enchantment %d here, %s in the game" % (what, rec["enchant"], game or "none"))
        return
    row = bz.by_id("SpellItemEnchantment").get(rec["enchant"])
    if row is None:
        p.missing("enchantment %d" % rec["enchant"], "%s: the game has no enchantment %d" % (what, rec["enchant"]))
        return
    own = [[int(row["Effect_%d" % k]), int(row["EffectArg_%d" % k]), int(row["EffectPointsMin_%d" % k])]
           for k in range(3) if int(row["Effect_%d" % k])]
    if rec.get("effects", []) != own:
        p.differs("%s effects" % key, "%s: enchantment %d's effects %s here, %s in the game"
                  % (what, rec["enchant"], rec.get("effects", []), own))


def check_professions(bz, p, d):
    lines, spells, sets = bz.by_id("SkillLine"), bz.by_id("SpellName"), bz.by_id("ItemSet")
    abilities, effects = bz.by("SkillLineAbility", "Spell"), bz.by("SpellEffect", "SpellID")
    for prof in d["professions"]:
        pid = prof["id"]
        p.checked("professions")
        row = lines.get(pid)
        if not row:
            p.missing("skill line %d" % pid, "%s: the game has no skill line %d" % (prof["name"], pid))
            continue
        if prof["name"] != row["DisplayName_lang"]:
            p.differs("skill line %d name" % pid, "%s: the game calls skill line %d %r" % (prof["name"], pid, row["DisplayName_lang"]))
        check_names(bz, p, "skill line %d name" % pid, prof["name"], prof.get("names"), "SkillLine", "DisplayName_lang", pid)
        for r in prof["recipes"]:
            sid = r["spell"]
            what = "%s: %s (spell %d)" % (prof["name"], r["name"], sid)
            p.checked("recipes")
            if sid not in spells:
                p.missing("spell %d" % sid, "%s: the game has no such spell" % what)
                continue
            if r["name"] != spells[sid]["Name_lang"]:
                p.differs("spell %d name" % sid, "%s: the game calls the spell %r" % (what, spells[sid]["Name_lang"]))
            check_names(bz, p, "spell %d name" % sid, what, r.get("names"), "SpellName", "Name_lang", sid)
            abil = [a for a in abilities.get(sid, []) if bz.profession_of(int(a["SkillLine"])) == pid]
            if not abil:
                p.missing("recipe %d" % sid, "%s: the game doesn't list the spell under skill line %d" % (what, pid))
            else:
                a = abil[0]
                for field, game in (("yellow", int(a["TrivialSkillLineRankLow"])), ("grey", int(a["TrivialSkillLineRankHigh"]))):
                    if game and r.get(field) != game:
                        p.differs("recipe %d %s" % (sid, field), "%s: %s at %s here, %d in the game" % (what, field, r.get(field), game))
                if r["skill"] < int(a["MinSkillLineRank"]):
                    p.differs("recipe %d skill" % sid, "%s: learnt at %d here, the game asks %s" % (what, r["skill"], a["MinSkillLineRank"]))
            # (reagents and the item made: as the spell's own rows have them)
            game_reagents = bz.reagents(sid)
            if sorted(map(tuple, r.get("reagents", []))) != sorted(map(tuple, game_reagents)):
                p.differs("recipe %d reagents" % sid, "%s: reagents %s here, %s in the game" % (what, r.get("reagents", []), game_reagents))
            for iid, _ in r.get("reagents", []):
                check_item_ref(bz, p, iid, what + ", a reagent")
            if r.get("item"):
                made = {int(e["EffectItemType"]): int(float(e["EffectBasePointsF"] or 0)) for e in effects.get(sid, [])
                        if e["Effect"] in ("24", "157") and int(e["EffectItemType"])}
                if r["item"] not in made:
                    p.differs("recipe %d item" % sid, "%s: makes item %d here, %s in the game" % (what, r["item"], sorted(made) or "none"))
                elif made[r["item"]] > 1 and r.get("made", 1) != made[r["item"]]:
                    p.differs("recipe %d count" % sid, "%s: makes %s here, %d in the game" % (what, r.get("made", 1), made[r["item"]]))
                check_item_ref(bz, p, r["item"], what + ", the item made")
            if r.get("recipe_item"):
                ri = r["recipe_item"]
                check_item_ref(bz, p, ri, what + ", the recipe item")
                game = bz.item(ri)
                if game and bz.by_id("ItemSparse").get(ri):
                    if sid not in bz.item_spells(ri):
                        p.differs("recipe %d recipe item" % sid, "%s: recipe item %d doesn't teach the spell in the game" % (what, ri))
                    # (more than both the recipe item and the ability ask: the game says neither)
                    ability = int(abil[0]["MinSkillLineRank"]) if abil else 0
                    if game["skill_rank"] and r["skill"] > max(game["skill_rank"], ability):
                        p.differs("recipe %d skill item" % sid, "%s: learnt at %d here, recipe item %d asks %d"
                                  % (what, r["skill"], ri, game["skill_rank"]))
            if r.get("set") and r["set"] not in sets:
                p.missing("item set %d" % r["set"], "%s: the game has no item set %d" % (what, r["set"]))
            if "enchant" in r:
                check_enchant(bz, p, "recipe %d" % sid, what, sid, r)
    for k, e in d.get("enchant_items", {}).items():
        iid = int(k)
        what = "enchantment item %d" % iid
        check_item_ref(bz, p, iid, what)
        if bz.item(iid) is not None and e["spell"] not in bz.item_spells(iid):
            p.differs("enchant item %d spell" % iid, "%s: spell %d here, the game's item has %s"
                      % (what, e["spell"], sorted(bz.item_spells(iid)) or "none"))
            continue
        check_enchant(bz, p, "enchant item %d" % iid, what, e["spell"], e)
    for k, name in d.get("sets", {}).items():
        sid = int(k)
        p.checked("item sets")
        if sid not in sets:
            p.missing("item set %d" % sid, "item set %d %r is not in the game" % (sid, name))
        elif name != sets[sid]["Name_lang"]:
            p.differs("item set %d name" % sid, "item set %d is called %r here, %r in the game" % (sid, name, sets[sid]["Name_lang"]))
    for k in d.get("recipe_items", {}):
        check_item_ref(bz, p, int(k), "a recipe item's sources")
    for k in d.get("recipe_instances", {}):
        check_item_ref(bz, p, int(k), "a recipe item's instances")
    for inst in d.get("instances", {}).values():
        check_instance(bz, p, dict(inst, lfg=[inst["lfg"]] if "lfg" in inst else []))
    for k in d.get("vendor_prices", {}):
        check_item_ref(bz, p, int(k), "a vendor price")
    check_items(bz, p, d.get("items", {}))


# ---------------------------------------------------------------------- LibForeverFactions
def check_factions(bz, p, d):
    factions = bz.by_id("Faction")
    # (the races WoW Forever has, as the dataset names them: the game's masks also hold races it hasn't)
    playable = {r for f in d["factions"] for s in f.get("starts", []) for r in s["races"]}
    bits = {r: b for r, b in bz.race_bits().items() if r in playable}
    for f in d["factions"]:
        fid = f["id"]
        what = "%s (faction %d)" % (f["name"], fid)
        p.checked("factions")
        row = factions.get(fid)
        if not row:
            p.missing("faction %d" % fid, "%s: the game has no such faction" % what)
            continue
        if f["name"] != row["Name_lang"]:
            p.differs("faction %d name" % fid, "%s: the game calls it %r" % (what, row["Name_lang"]))
        check_names(bz, p, "faction %d name" % fid, what, f.get("names"), "Faction", "Name_lang", fid)
        if f.get("description") and f["description"] != row["Description_lang"]:
            p.differs("faction %d description" % fid, "%s: the description differs from the game's" % what)
        if int(row["ParentFactionID"] or 0) != (f.get("parent") or 0) and f.get("parent") is not None:
            p.differs("faction %d parent" % fid, "%s: parent %s here, %s in the game" % (what, f.get("parent"), row["ParentFactionID"]))
        # (starting reputation: each of the faction's four race masks with its base and flags)
        game = set()
        for i in range(4):
            mask = (int(row["ReputationRaceMasks%d_0" % i]) & 0xFFFFFFFF) | ((int(row["ReputationRaceMasks%d_1" % i]) & 0xFFFFFFFF) << 32)
            if mask:
                races = tuple(sorted(r for r, b in bits.items() if mask >> b & 1))
                game.add((races, int(row["ReputationBase_%d" % i]), int(row["ReputationFlags_%d" % i])))
        here = {(tuple(sorted(s["races"])), s["base"], s["flags"]) for s in f.get("starts", [])}
        if here and here != game:
            p.differs("faction %d starts" % fid, "%s: starting reputation %s here, %s in the game"
                      % (what, sorted(here - game), sorted(game - here)))
        for entry in f.get("rewards", []):
            standing, iid = entry[0], entry[1]
            check_item_ref(bz, p, iid, what + ", a reward")
            it = bz.item(iid)
            if not it:
                continue
            if it["faction"] and it["faction"] != fid:
                p.differs("reward %d faction" % iid, "%s: reward item %d asks for faction %d in the game" % (what, iid, it["faction"]))
            # (the library's standings run 1 Hated .. 8 Exalted, ItemSparse's MinReputation 0 .. 7)
            elif it["faction"] == fid and it["rep"] + 1 != standing:
                p.differs("reward %d standing" % iid, "%s: reward item %d at standing %d here, %d in the game"
                          % (what, iid, standing, it["rep"] + 1))
    for qid, q in d.get("quests", {}).items():
        for entry in q.get("reputation", []):
            p.checked("quest reputation rewards")
            if entry[0] not in factions:
                p.missing("faction %d" % entry[0], "quest %s %r gives reputation with faction %d, not in the game" % (qid, q.get("title"), entry[0]))
    for k in d.get("prices", {}):
        check_item_ref(bz, p, int(k), "a reward price")
    check_items(bz, p, d.get("items", {}))


# ---------------------------------------------------------------------- dLootTable's own data
class LuaData:
    """The tables a generated Data/*.lua file sets (ns.Name = { ... }), as Python values: a table with
    keys is a dict (its list part under 1, 2, ...), one without a list. Only what tools/luaout.py writes:
    strings, numbers, booleans, tables; every other statement is skipped."""

    TOKEN = re.compile(r'--\[(=*)\[.*?\]\1\]|--[^\n]*|"(?:\\.|[^"\\\n])*"|[A-Za-z_][A-Za-z0-9_.]*'
                       r'|\d+(?:\.\d+)?(?:[eE][-+]?\d+)?|~=|\.\.\.|[{}\[\]=,;()-]|\S', re.S)
    ESCAPES = {"n": "\n", "t": "\t", "\\": "\\", '"': '"', "'": "'"}

    def __init__(self, text):
        self.toks = [m.group(0) for m in self.TOKEN.finditer(text) if not m.group(0).startswith("--")]
        self.pos = 0
        self.tables = {}
        while self.pos < len(self.toks):
            t = self.toks[self.pos]
            if t.startswith("ns.") and self.toks[self.pos + 1:self.pos + 2] == ["="]:
                self.pos += 2
                self.tables[t[3:]] = self.value()
            else:
                self.pos += 1

    @classmethod
    def unquote(cls, s):
        return re.sub(r'\\(\d{1,3}|.)', lambda m: chr(int(m.group(1))) if m.group(1).isdigit()
                      else cls.ESCAPES.get(m.group(1), m.group(1)), s[1:-1])

    def value(self):
        t = self.toks[self.pos]
        self.pos += 1
        if t == "{":
            return self.table()
        if t == "-":
            return -self.value()
        if t[0] == '"':
            return self.unquote(t)
        if t[0].isdigit():
            return float(t) if "." in t or "e" in t.lower() else int(t)
        if t in ("true", "false"):
            return t == "true"
        if t == "nil":
            return None
        raise ValueError("not data: %r" % t)

    def table(self):
        keyed, items = {}, []
        while True:
            t = self.toks[self.pos]
            if t == "}":
                self.pos += 1
                break
            if t in (",", ";"):
                self.pos += 1
            elif t == "[":
                self.pos += 1
                k = self.value()
                self.pos += 2   # (] =)
                keyed[k] = self.value()
            elif self.toks[self.pos + 1] == "=" and (t[:1].isalpha() or t[:1] == "_"):
                self.pos += 2
                keyed[t] = self.value()
            else:
                items.append(self.value())
        if not keyed:
            return items
        keyed.update((i + 1, v) for i, v in enumerate(items))
        return keyed


def as_map(v):
    """a Lua table read as a dict (an empty one reads as [])"""
    return v if isinstance(v, dict) else {}


def read_addon(folder):
    """dLootTable's generated data: every table Data/*.lua sets, Names: { language: Data/Names' table },
    build: the client build Data/Instances.lua was made from"""
    data, build = {"Names": {}}, None
    for path in sorted(glob.glob(os.path.join(folder, "Data", "*.lua"))):
        with open(path, encoding="utf-8") as f:
            text = f.read()
        if build is None or os.path.basename(path) == "Instances.lua":
            m = re.search(r"\(client build (\d+(?:\.\d+)+)\)", text)
            build = m.group(1) if m else build
        data.update(LuaData(text).tables)
    for path in sorted(glob.glob(os.path.join(folder, "Data", "Names", "*.lua"))):
        with open(path, encoding="utf-8") as f:
            data["Names"][os.path.splitext(os.path.basename(path))[0]] = LuaData(f.read()).tables.get("Names", {})
    if not build:
        raise SystemExit("%s: no Data/*.lua names the client build it was made from" % folder)
    data["build"] = build
    return data


# (the class bits of the nine classes WoW Forever has: 1 Warrior .. 1024 Druid, as tools/build_data.py's)
ALL_CLASSES = 1 | 2 | 4 | 8 | 16 | 64 | 128 | 256 | 1024


def check_addon(bz, p, d):
    """Data/*.lua: dungeons and raids, items, item sets, PvP, holidays, maps, names in other languages"""
    maps, lfg = bz.by_id("Map"), bz.by_id("GroupFinderActivity")
    displays = bz.memo("displays", lambda: set(bz.by_id("CreatureDisplayInfo")) if bz.w.has("CreatureDisplayInfo") else None)

    def check_look(look, what):
        if look and displays is not None:
            p.checked("portraits")
            if look not in displays:
                p.missing("display %d" % look, "%s: the game has no creature display %d (its portrait)" % (what, look))

    # what the addon adds to LibForeverLoot's dungeons and raids (Instances.lua: ns.InstanceExtras, by
    # map .. ":" .. group-finder activity; the library's own records are checked before its releases)
    for key, x in sorted(as_map(d.get("InstanceExtras")).items()):
        m, a = (int(v) for v in str(key).split(":"))
        row = maps.get(m)
        what = "%s (map %d)" % (row["MapName_lang"] if row else "?", m)
        p.checked("instances")
        if not row:
            p.missing("map %d" % m, "%s: the game has no such map" % what)
        if a:
            g = lfg.get(a)
            if not g:
                p.missing("lfg %d" % a, "%s: the game has no group-finder activity %d" % (what, a))
            elif int(g["MapID"]) != m:
                p.differs("lfg %d map" % a, "%s: group-finder activity %d is for map %s" % (what, a, g["MapID"]))
        x = as_map(x)
        loot, drop, looks = as_map(x.get("loot")), as_map(x.get("drop")), as_map(x.get("look"))
        for r in sorted(set(loot) | set(drop) | set(looks), key=str):
            if isinstance(r, int):
                p.checked("bosses")
                e = bz.encounter(r)
                if not e:
                    p.missing("encounter %d" % r, "%s: the game has no encounter %d" % (what, r))
                elif int(e["MapID"]) != m:
                    p.differs("encounter %d map" % r, "%s: encounter %d is on map %s" % (what, r, e["MapID"]))
        for r, look in sorted(looks.items(), key=lambda t: str(t[0])):
            check_look(look, "%s, %s" % (what, r))
        for iid in list(x.get("shared") or [])[0::2]:
            check_item_ref(bz, p, iid, "%s, shared loot" % what)
        for r, items in sorted(loot.items(), key=lambda t: str(t[0])):
            for iid in list(items)[0::2]:
                check_item_ref(bz, p, iid, "%s, %s" % (what, r))

    # dungeons and raids (Instances.lua of a release before the loot came from LibForeverLoot: a baseline)
    for inst in d.get("Instances", []):
        m, gfa = inst.get("map", 0), inst.get("gfa", [])
        what = "%s (map %d)" % (inst["name"], m)
        p.checked("instances")
        rows = []
        for a in gfa:
            g = lfg.get(a)
            if not g:
                p.missing("lfg %d" % a, "%s: the game has no group-finder activity %d" % (what, a))
            elif int(g["MapID"]) != m:
                p.differs("lfg %d map" % a, "%s: group-finder activity %d is for map %s" % (what, a, g["MapID"]))
            else:
                rows.append(g)
        row = maps.get(m)
        if inst.get("world"):
            pass
        elif not row:
            p.missing("map %d" % m, "%s: the game has no such map" % what)
        else:
            names = {row["MapName_lang"]} | {g[f] for g in rows for f in ("FullName_lang", "ShortName_lang")}
            if inst["name"] not in names:
                p.differs("map %d name" % m, "%s: the game calls it %r" % (what, row["MapName_lang"]))
            # (levels and group sizes as the group finder has them; a raid it doesn't list: an instance
            # map of raids)
            if rows:
                game = {"min": min(int(g["MinLevel"]) or 99 for g in rows),
                        "max": max(int(g["MaxLevelSuggestion"]) for g in rows),
                        "sizes": sorted({int(g["MaxPlayers"]) or int(row["MaxPlayers"]) for g in rows})}
                for k in ("min", "max", "sizes"):
                    if inst.get(k) != game[k]:
                        p.differs("map %d %s" % (m, k), "%s: %s %s here, %s in the group finder" % (what, k, inst.get(k), game[k]))
                cats = {int(g["GroupFinderCategoryID"]) for g in rows}
                raid = 114 in cats and 2 not in cats
            else:
                raid = row["InstanceType"] == "2"
            if bool(inst.get("raid")) != raid:
                p.differs("map %d raid" % m, "%s: %s here, %s in the game" % (
                    what, "a raid" if inst.get("raid") else "a dungeon", "a raid" if raid else "a dungeon"))
        for b in inst.get("bosses", []):
            bwhat = "%s, %s" % (inst["name"], b["name"])
            p.checked("bosses")
            eid = b.get("enc")
            if eid:
                e = bz.encounter(eid)
                if not e:
                    p.missing("encounter %d" % eid, "%s: the game has no encounter %d" % (bwhat, eid))
                else:
                    if not inst.get("world") and int(e["MapID"]) != m:
                        p.differs("encounter %d map" % eid, "%s: encounter %d is on map %s, not %d" % (bwhat, eid, e["MapID"], m))
                    if b.get("gameName", b["name"]) != e["Name_lang"]:
                        p.differs("encounter %d name" % eid, "%s: the game calls encounter %d %r" % (bwhat, eid, e["Name_lang"]))
            check_look(b.get("look"), bwhat)
            loot = b.get("loot", [])
            for iid in loot[0::2]:
                check_item_ref(bz, p, iid, bwhat)

    # items (Items.lua): quality, the level they need, the classes they're for, English names
    qual, levels = as_map(d.get("ItemQuality")), as_map(d.get("ItemLevel"))
    classes, names = as_map(d.get("ItemClasses")), as_map(d.get("ItemNames"))
    for iid in sorted(set(qual) | set(levels) | set(classes) | set(names)):
        p.checked("items")
        g = bz.item(iid)
        if g is None:
            p.missing("item %d" % iid, "item %d %r is not in the game" % (iid, names.get(iid)))
            continue
        what = "item %d %r" % (iid, names.get(iid) or g["name"])
        if iid in qual and g["quality"] is not None and qual[iid] != g["quality"]:
            p.differs("item %d quality" % iid, "%s: quality %s here, %s in the game" % (what, qual[iid], g["quality"]))
        if g["level"] is not None:
            want = g["level"] if g["level"] > 1 else None
            if levels.get(iid) != want:
                p.differs("item %d level" % iid, "%s: needs level %s here, %s in the game" % (what, levels.get(iid), want))
        if g["classes"] is not None:
            mask = g["classes"] & ALL_CLASSES if g["classes"] > 0 else 0
            want = mask if mask not in (0, ALL_CLASSES) else None
            if classes.get(iid) != want:
                p.differs("item %d classes" % iid, "%s: classes %s here, %s in the game" % (what, classes.get(iid), want))
        if g["name"] and names.get(iid) and names[iid] != g["name"]:
            p.differs("item %d name" % iid, "item %d is called %r here, %r in the game" % (iid, names[iid], g["name"]))

    # item sets (Sets.lua, and the names in Professions.lua): name, pieces, bonuses
    sets, bonuses = bz.by_id("ItemSet"), bz.by("ItemSetSpell", "ItemSetID")
    for s in d.get("Sets", []):
        sid = s["id"]
        what = "item set %d %r" % (sid, s.get("name"))
        p.checked("item sets")
        row = sets.get(sid)
        if not row:
            p.missing("item set %d" % sid, "%s is not in the game" % what)
            continue
        if s.get("name") != row["Name_lang"]:
            p.differs("item set %d name" % sid, "%s: the game calls it %r" % (what, row["Name_lang"]))
        bonus = s.get("bonus", [])
        here = sorted(zip(bonus[0::2], bonus[1::2]))
        game = sorted((int(r["Threshold"]), int(r["SpellID"])) for r in bonuses.get(sid, []))
        if here != game:
            p.differs("item set %d bonus" % sid, "%s: bonuses %s here, %s in the game" % (what, here, game))
        listed = {int(row["ItemID_%d" % k] or 0) for k in range(17)}
        for iid in s.get("items", []):
            check_item_ref(bz, p, iid, what + ", a piece")
            g = bz.item(iid)
            if g and iid not in listed and g["set"] is not None and g["set"] != sid:
                p.differs("item set %d piece %d" % (sid, iid), "%s: item %d is a piece here, not in the game" % (what, iid))
    for sid, name in sorted(as_map(d.get("ItemSets")).items()):
        p.checked("item sets")
        if sid not in sets:
            p.missing("item set %d" % sid, "item set %d %r is not in the game" % (sid, name))
        elif name != sets[sid]["Name_lang"]:
            p.differs("item set %d name" % sid, "item set %d is called %r here, %r in the game" % (sid, name, sets[sid]["Name_lang"]))
    for iid in as_map(d.get("SetSources")):
        check_item_ref(bz, p, iid, "a set piece's sources")
    for iid in as_map(d.get("RecipeSourcesExtra")):
        check_item_ref(bz, p, iid, "a recipe item's sources")

    # PvP (PvP.lua): the ranks' rewards, what honor buys, the battlegrounds
    pvp = as_map(d.get("PvP"))
    for rank, items in sorted(as_map(pvp.get("ranks")).items()):
        for iid in items:
            check_item_ref(bz, p, iid, "a rank %d reward" % rank)
            g = bz.item(iid)
            if g and g["pvp"] is not None and g["pvp"] != rank:
                p.differs("item %d rank" % iid, "item %d %r: a rank %d reward here, rank %s in the game" % (iid, g["name"], rank, g["pvp"]))
    for r in pvp.get("honor", []):
        check_item_ref(bz, p, r[0], "what honor buys")
        if len(r) > 4 and r[4]:
            check_item_ref(bz, p, r[4], "a mark of honor item %d costs" % r[0])
    factions = bz.by_id("Faction")
    for bg in pvp.get("battlegrounds", []):
        what = "%s (map %d)" % (bg["name"], bg["map"])
        p.checked("battlegrounds")
        g = lfg.get(bg["gfa"])
        if not g:
            p.missing("lfg %d" % bg["gfa"], "%s: the game has no group-finder activity %d" % (what, bg["gfa"]))
        else:
            rows = [r for r in lfg.values() if r["GroupFinderCategoryID"] == "118" and int(r["MapID"]) == bg["map"]]
            game = {"map": int(g["MapID"]), "name": g["FullName_lang"], "size": int(g["MaxPlayers"]),
                    "min": min((int(r["MinLevel"]) for r in rows), default=None),
                    "max": max((int(r["MaxLevelSuggestion"]) for r in rows), default=None)}
            for k, v in game.items():
                if bg.get(k) != v:
                    p.differs("battleground %d %s" % (bg["map"], k), "%s: %s %r here, %r in the group finder" % (what, k, bg.get(k), v))
        for fid in bg.get("factions", []):
            if fid not in factions:
                p.missing("faction %d" % fid, "%s: the game has no faction %d" % (what, fid))

    # holidays (Events.lua): name, and the holiday its items ask for
    hnames, holidays = bz.by_id("HolidayNames"), bz.by_id("Holidays")
    for e in d.get("Events", []):
        what = "%s (holiday %d)" % (e["name"], e["id"])
        p.checked("holidays")
        if e["id"] not in hnames:
            p.missing("holiday %d" % e["id"], "%s: the game has no such holiday" % what)
            continue
        if e["name"] != hnames[e["id"]]["Name_lang"]:
            p.differs("holiday %d name" % e["id"], "%s: the game calls it %r" % (what, hnames[e["id"]]["Name_lang"]))
        for iid in e.get("items", []):
            check_item_ref(bz, p, iid, what)
            g = bz.item(iid)
            h = holidays.get(g["holiday"]) if g and g["holiday"] else None
            if h and int(h["HolidayNameID"]) != e["id"]:
                p.differs("item %d holiday" % iid, "%s: item %d is for holiday %s in the game" % (what, iid, h["HolidayNameID"]))

    # the bosses' places on the dungeon maps (Maps.lua): their portraits
    for m, bosses in sorted(as_map(d.get("BossPlaces")).items()):
        if m not in maps:
            p.missing("map %d" % m, "boss places: the game has no map %d" % m)
        for name, place in sorted(as_map(bosses).items()):
            check_look(place[3] if len(place) > 3 else 0, "%s on map %d" % (name, m))
    for m in as_map(d.get("DungeonMaps")):
        p.checked("dungeon maps")
        if m not in maps:
            p.missing("map %d" % m, "dungeon maps: the game has no map %d" % m)

    # quests (Quests.lua): the game has no table of them, but of the items they give and ask for
    for qid, q in sorted(as_map(d.get("Quests")).items()):
        for iid in q.get("r", []) + q.get("ch", []):
            check_item_ref(bz, p, iid, "quest %d's reward" % qid)
        for o in q.get("o", []):
            if isinstance(o, str) and o[:1] == "i":
                check_item_ref(bz, p, int(re.match(r"i(\d+)", o).group(1)), "quest %d's objective" % qid)

    # names in the other languages (Data/Names): bosses, dungeons, holidays, professions, item sets
    tables = {"boss": ("DungeonEncounter", "Name_lang"), "inst": ("GroupFinderActivity", "FullName_lang"),
              "event": ("HolidayNames", "Name_lang"), "skill": ("SkillLine", "DisplayName_lang"),
              "set": ("ItemSet", "Name_lang")}
    for loc, groups in sorted(d.get("Names", {}).items()):
        for key, names in sorted(as_map(groups).items()):
            if key not in tables:
                continue
            table, field = tables[key]
            game = bz.localized(table, loc, field)
            for i, name in sorted(as_map(names).items()):
                p.checked("names in other languages")
                want = game.get(i)
                if key == "boss" and not want:
                    want = (bz.hot_enc_loc.get(loc, {}).get(i) or {}).get("Name_lang")
                if want is None:
                    p.missing("%s %d %s" % (key, i, loc), "%s %d: the game has no %s name (%s)" % (table, i, loc, name))
                elif name != want:
                    p.differs("%s %d %s" % (key, i, loc), "%s %d: %s name %r here, %r in the game" % (table, i, loc, name, want))


# ---------------------------------------------------------------------- LibForeverQuests
def check_quests(bz, p, d):
    """the client has no table of quests: what they name is checked, each against its own table"""
    maps, ui_maps, spells, races = bz.by_id("Map"), bz.by_id("UiMap"), bz.by_id("SpellName"), bz.by_id("ChrRaces")
    for field, table, column, what in (("zones", "AreaTable", "AreaName_lang", "zone"),
                                       ("categories", "QuestSort", "SortName_lang", "category")):
        rows = bz.by_id(table)
        for k, rec in d[field].items():
            i = int(k)
            p.checked(field)
            if i not in rows:
                p.missing("%s %d" % (what, i), "%s %d %r is not in the game" % (what, i, rec["name"]))
                continue
            if rec["name"] != rows[i][column].strip():
                p.differs("%s %d name" % (what, i), "%s %d is called %r here, %r in the game" % (what, i, rec["name"], rows[i][column]))
            check_names(bz, p, "%s %d name" % (what, i), "%s %d" % (what, i), rec.get("names"), table, column, i)
            if rec.get("parent") and int(rows[i]["ParentAreaID"]) != rec["parent"]:
                p.differs("zone %d parent" % i, "zone %d: in zone %d here, %s in the game" % (i, rec["parent"], rows[i]["ParentAreaID"]))
    for k, q in d["quests"].items():
        what = "quest %s %r" % (k, q["title"])
        p.checked("quests")
        for field in ("rewards", "choices"):
            for iid, _ in q.get(field, []):
                check_item_ref(bz, p, iid, what + ", " + field)
        for kind, i, _ in q.get("objectives", []):
            if kind == "item":
                check_item_ref(bz, p, i, what + ", an objective")
        for s in q.get("starts", []):
            if s[0] == "i":
                check_item_ref(bz, p, int(s[1:]), what + ", the item that starts it")
        for table, name, ids in ((spells, "spell", q.get("spells", [])), (maps, "map", q.get("instances", [])),
                                 (races, "race", q.get("races", []))):
            for i in ids:
                p.checked(name + " references")
                if i not in table:
                    p.missing("%s %d" % (name, i), "%s: the game has no %s %d" % (what, name, i))
    for field in ("npcs", "objects"):
        for k, rec in d[field].items():
            if rec.get("place"):
                p.checked("places")
                if rec["place"][0] not in ui_maps:
                    p.missing("ui map %d" % rec["place"][0], "%s %s %r: the game has no map %d" % (field, k, rec["name"], rec["place"][0]))
            if rec.get("instance") and rec["instance"] not in maps:
                p.missing("map %d" % rec["instance"], "%s %s %r: the game has no instance %d" % (field, k, rec["name"], rec["instance"]))
    check_items(bz, p, d.get("items", {}))


CHECKS = {"loot": check_loot, "professions": check_professions, "factions": check_factions, "quests": check_quests,
          "addon": check_addon}


def verify(kind, data, bz):
    p = Problems()
    CHECKS[kind](bz, p, data)
    return p


def report(kind, build, p, known):
    """known: the baseline's problems; one of them is known only as it was (a value that differs
    otherwise now, or that the baseline lacked, is new)"""
    def is_known(k, v):
        return k in known and (v[0] == "missing" or known[k] == v)
    new = {k: v for k, v in p.found.items() if not is_known(k, v)}
    old = {k: v for k, v in p.found.items() if is_known(k, v)}
    lines = ["## Checked against WoW Forever's own data (build %s)" % build, "",
             "The client's tables and the server's hotfixes: " + ", ".join(
                 "%d %s" % (n, w) for w, n in sorted(p.counts.items())) + ".", ""]
    if not p.found:
        lines.append("Everything matches.")
    for title, group in (("New: the last release had none of these", new), ("Known: the last release had these too", old)):
        if not group:
            continue
        lines += ["### %s (%d)" % (title, len(group)), ""]
        by_kind = collections.Counter(kind for kind, _ in group.values())
        lines.append(", ".join("%d %s" % (n, k) for k, n in sorted(by_kind.items())) + ".")
        lines.append("")
        for key in sorted(group, key=lambda k: (group[k][0], k))[:SHOWN]:
            lines.append("- %s: %s" % group[key])
        if len(group) > SHOWN:
            lines.append("- ... and %d more" % (len(group) - SHOWN))
        lines.append("")
    return "\n".join(lines).rstrip() + "\n", new


def load(kind, path):
    """a library's dataset (JSON), or the Data of the addon in that folder"""
    if kind == "addon":
        return read_addon(path)
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def main(argv=None):
    ap = argparse.ArgumentParser(description="Checks a library's dataset, or dLootTable's data, against WoW Forever's own data.")
    ap.add_argument("kind", choices=sorted(CHECKS))
    ap.add_argument("dataset", help="the dataset (JSON); for addon, the addon's folder")
    ap.add_argument("--cache", default=os.path.join(os.path.dirname(HERE), "cache"))
    ap.add_argument("--hotfixes", default=os.path.join(HERE, "hotfixes.json"))
    ap.add_argument("--baseline", help="the data the last release shipped: its problems are known")
    ap.add_argument("--report", help="write the report (Markdown) here as well")
    ap.add_argument("--allow-new", action="store_true", help="report new problems without failing")
    ap.add_argument("--notes", help="when it passes, add a line saying so to these release notes (Markdown)")
    args = ap.parse_args(argv)
    data = load(args.kind, args.dataset)
    bz = Blizzard(args.cache, data["build"], args.hotfixes)
    p = verify(args.kind, data, bz)
    known = {}
    b = args.baseline
    if b and (glob.glob(os.path.join(b, "Data", "*.lua")) if os.path.isdir(b) else os.path.exists(b) and os.path.getsize(b)):
        known = verify(args.kind, load(args.kind, b), bz).found
    text, new = report(args.kind, data["build"], p, known)
    print(text, end="")
    if args.report:
        with open(args.report, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
    if new and not args.allow_new:
        print("::error::%d new difference(s) from WoW Forever's own data: see the report above" % len(new), file=sys.stderr)
        return 4
    if args.notes:
        counts = ", ".join("%d %s" % (n, w) for w, n in sorted(p.counts.items()) if w != "names in other languages")
        found = "everything matches" if not p.found else "%d known difference%s, listed in the run's summary" % (
            len(p.found), "" if len(p.found) == 1 else "s")
        with open(args.notes, "a", encoding="utf-8", newline="\n") as f:
            f.write("- Checked against WoW Forever's own data (client build %s and the server's hotfixes): %s; %s.\n"
                    % (data["build"], counts, found))
    return 0


if __name__ == "__main__":
    sys.exit(main())
