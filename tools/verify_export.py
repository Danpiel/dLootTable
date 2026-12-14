#!/usr/bin/env python3
# Checks a library's dataset (an export of tools/build_data.py, as LibForeverLoot, LibForeverProfessions
# and LibForeverFactions ship it in dataset/*.json) against Blizzard's own data for the client build the
# dataset names:
#   - the WoW Forever client's tables (wago.tools' CSVs, as tools/sources.py's Wago reads them);
#   - the server's hotfixes (tools/hotfixes.json: the items and encounters of raidbots' verified
#     DBCache.bin, tools/read_hotfixes.py).
# It reads the finished dataset, not the build's sources, so it also catches what the build got wrong.
#
# Checked: every item exists (the Item table or a hotfix) with the game's name and quality; dungeons:
# their map, group-finder activities and encounters (and those encounters' map), names in every
# language; professions: the skill line, each recipe's spell and its place under the profession,
# yellow and grey skill, reagents, the item made, the recipe item teaching that spell and the skill it
# asks; factions: name, parent, description, starting reputation by race, and what each reward asks
# (MinFactionID, MinReputation). The client has no table of creatures, objects or quests: those stay
# unchecked.
#
# A problem is "missing" (an ID the game hasn't) or "differs" (a value the game has otherwise). With
# --baseline (the dataset the last release shipped), the problems that one had too are known: listed,
# but only new ones fail the run (exit 4), so a release stops before it ships something the game
# contradicts. --allow-new reports them without failing.
#
# usage: python3 tools/verify_export.py loot|professions|factions <dataset.json> [--cache cache]
#            [--hotfixes tools/hotfixes.json] [--baseline old.json] [--report report.md] [--allow-new]
import argparse
import collections
import json
import os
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
        self.hot_enc = {int(r["ID"]): r for r in hot.get("DungeonEncounter", {}).get("enUS", [])}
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
        out = {"name": s["Display_lang"] if s else None,
               "quality": int(s["OverallQualityID"]) if s else None,
               "faction": int(s["MinFactionID"]) if s else 0,
               "rep": int(s["MinReputation"]) if s else 0,
               "skill_rank": int(s["RequiredSkillRank"]) if s else 0}
        h = self.hot_items.get(iid)
        if h:
            out.update(quality=h["OverallQualityID"], faction=h["MinFactionID"], rep=h["MinReputation"])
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
def check_loot(bz, p, d):
    maps, lfg = bz.by_id("Map"), bz.by_id("GroupFinderActivity")
    for inst in d["instances"]:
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
                    if b["name"] != e["Name_lang"]:
                        p.differs("encounter %d name" % eid, "%s: the game calls encounter %d %r" % (bwhat, eid, e["Name_lang"]))
                    if eid in bz.by_id("DungeonEncounter"):
                        check_names(bz, p, "encounter %d name" % eid, bwhat, b.get("names"), "DungeonEncounter", "Name_lang", eid)
            for entry in b.get("loot", []):
                iid = entry[0] if isinstance(entry, list) else entry
                check_item_ref(bz, p, int(iid), bwhat)
    check_items(bz, p, d.get("items", {}))


# ---------------------------------------------------------------------- LibForeverProfessions
def check_professions(bz, p, d):
    lines, spells, sets = bz.by_id("SkillLine"), bz.by_id("SpellName"), bz.by_id("ItemSet")
    abilities, reagents, effects = bz.by("SkillLineAbility", "Spell"), bz.by("SpellReagents", "SpellID"), bz.by("SpellEffect", "SpellID")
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
            game_reagents = []
            for row in reagents.get(sid, []):
                game_reagents += [[int(row["Reagent_%d" % i]), int(row["ReagentCount_%d" % i])]
                                  for i in range(8) if int(row["Reagent_%d" % i])]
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
    for k, name in d.get("sets", {}).items():
        sid = int(k)
        p.checked("item sets")
        if sid not in sets:
            p.missing("item set %d" % sid, "item set %d %r is not in the game" % (sid, name))
        elif name != sets[sid]["Name_lang"]:
            p.differs("item set %d name" % sid, "item set %d is called %r here, %r in the game" % (sid, name, sets[sid]["Name_lang"]))
    for k in d.get("recipe_items", {}):
        check_item_ref(bz, p, int(k), "a recipe item's sources")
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


CHECKS = {"loot": check_loot, "professions": check_professions, "factions": check_factions}


def verify(kind, data, bz):
    p = Problems()
    CHECKS[kind](bz, p, data)
    return p


def report(kind, build, p, known):
    new = {k: v for k, v in p.found.items() if k not in known}
    old = {k: v for k, v in p.found.items() if k in known}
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


def main(argv=None):
    ap = argparse.ArgumentParser(description="Checks a library's dataset against WoW Forever's own data.")
    ap.add_argument("kind", choices=sorted(CHECKS))
    ap.add_argument("dataset")
    ap.add_argument("--cache", default=os.path.join(os.path.dirname(HERE), "cache"))
    ap.add_argument("--hotfixes", default=os.path.join(HERE, "hotfixes.json"))
    ap.add_argument("--baseline", help="the dataset the last release shipped: its problems are known")
    ap.add_argument("--report", help="write the report (Markdown) here as well")
    ap.add_argument("--allow-new", action="store_true", help="report new problems without failing")
    ap.add_argument("--notes", help="when it passes, add a line saying so to these release notes (Markdown)")
    args = ap.parse_args(argv)
    with open(args.dataset, encoding="utf-8") as f:
        data = json.load(f)
    bz = Blizzard(args.cache, data["build"], args.hotfixes)
    p = verify(args.kind, data, bz)
    known = set()
    if args.baseline and os.path.exists(args.baseline) and os.path.getsize(args.baseline):
        with open(args.baseline, encoding="utf-8") as f:
            known = set(verify(args.kind, json.load(f), bz).found)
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
