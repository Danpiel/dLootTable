# The dungeons and raids as the addon shows them: LibForeverLoot's records (the library's loot, which
# Instances.lua reads in the game) with what dLootTable's own data adds to them (Data/Instances.lua,
# ns.InstanceExtras). The library is built without QuestieDB's traces and NeedRoll's places; the addon
# with them, and its Data/Instances.lua carries only the difference:
#
#   ns.InstanceExtras[map .. ":" .. (first GroupFinderActivity ID or 0)] = {
#     floors = { its floors in Maps.lua }, quests = { quest IDs (Quests.lua) },
#     shared = { item, chance, ... }: loot to show once, in the shared record, and take off the
#       instance's other records (chance: the build's, where the library has none on them),
#     loot = { [record] = { item, chance, ... } }: what a record drops besides the library's,
#     drop = { [record] = { item, ... } }: the library's items a record doesn't show,
#     look = { [record] = CreatureDisplayInfo ID }: a portrait other than the library's }
#   record: its encounter ID; else "n" .. its first creature, "o" .. its first object; "shared" and
#   "trash" for those records; its name for a record with none of them.
#
# build_data.py writes the extras (extras()) and checks that merge() of them onto its own build without
# Questie and NeedRoll gives the loot its full build has; Instances.lua does in Lua what merge() does.
# tools/boss_order.py and tools/preview_data.py read the merged instances with load().
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
LIBRARY = os.path.join(REPO, "Libs", "LibForeverLoot", "dataset", "forever-loot.json")


def instance_key(inst):
    """an instance's key in ns.InstanceExtras (inst: a library record, as the dataset has it)"""
    lfg = inst.get("lfg") or [0]
    return "%d:%d" % (inst["map"], lfg[0])


def record_key(boss):
    """a boss record's key in an instance's extras (boss: a library record, as the dataset has it)"""
    if boss.get("encounter"):
        return boss["encounter"]
    if boss["kind"] in ("shared", "trash"):
        return boss["kind"]
    if boss.get("creatures"):
        return "n%d" % boss["creatures"][0]
    if boss.get("objects"):
        return "o%d" % boss["objects"][0]
    return boss["name"]


def loot_order(quality):
    """the data's order of loot: the best quality first (a quality not known counts as 2), then the
    likelier, then by ID"""
    return lambda item, chance: (-(quality.get(item) or 2), -chance, item)


def insert(loot, item, chance, order):
    """item into loot ([[item, chance]]) before the first entry the order puts after it; nothing if it's
    there already. The library's entries keep their order."""
    if any(i == item for i, _ in loot):
        return
    rank = order(item, chance)
    for j, (i, c) in enumerate(loot):
        if order(i, c) > rank:
            loot.insert(j, [item, chance])
            return
    loot.append([item, chance])


def extras(full, lib):
    """What the full build (full: its instances, as the dataset has them) shows that the build without
    Questie and NeedRoll (lib) doesn't, as ns.InstanceExtras' records without floors and quests:
    { instance key: { shared, loot, drop, look } }. Raises ValueError for a difference the extras can't
    say: an instance or a record (other than the shared one) only the full build has."""
    by_key = {instance_key(w): w for w in lib}
    out = {}
    for fw in full:
        k = instance_key(fw)
        lw = by_key.get(k)
        if lw is None:
            raise ValueError("%s (%s): only the build with Questie and NeedRoll has it" % (fw["name"], k))
        fb = {record_key(b): b for b in fw["bosses"]}
        lb = {record_key(b): b for b in lw["bosses"]}
        if len(fb) != len(fw["bosses"]) or len(lb) != len(lw["bosses"]):
            raise ValueError("%s: two records with one key" % fw["name"])
        f_shared = dict((i, c) for i, c in fb["shared"]["loot"]) if "shared" in fb else {}
        l_shared = {i for i, _ in lb["shared"]["loot"]} if "shared" in lb else set()
        moved = sorted(set(f_shared) - l_shared)
        # (the chance the library's records give it, which merge() takes: the build's only where it differs)
        best = {}
        for b in lw["bosses"]:
            if b["kind"] != "shared":
                for i, c in b["loot"]:
                    best[i] = max(best.get(i, 0), c)
        x = {"shared": [], "loot": {}, "drop": {}, "look": {}}
        for i in moved:
            x["shared"] += [i, f_shared[i] if f_shared[i] != best.get(i, 0) else 0]
        for rk, b in fb.items():
            lr = lb.get(rk)
            if lr is None:
                if rk == "shared":
                    continue
                raise ValueError("%s: %s only the build with Questie and NeedRoll has" % (fw["name"], b["name"]))
            if b.get("portrait") != lr.get("portrait"):
                x["look"][rk] = b.get("portrait")
            mine = {i for i, _ in b["loot"]}
            have = {i for i, _ in lr["loot"]}
            if rk == "shared":
                have |= set(moved)
            else:
                have -= set(moved)
                add = [v for i, c in b["loot"] if i not in have for v in (i, c)]
                if add:
                    x["loot"][rk] = add
            drop = sorted(have - mine)
            if drop:
                x["drop"][rk] = drop
        x = {f: v for f, v in x.items() if v}
        if x:
            out[k] = x
    return out


def merge(lib, extras_by_key, quality):
    """The library's instances (as the dataset has them) with the extras' loot and portraits, as
    Instances.lua makes them: new records, the library's left as they were."""
    order = loot_order(quality)
    out = []
    for lw in lib:
        x = extras_by_key.get(instance_key(lw)) or {}
        w = dict(lw, bosses=[dict(b, loot=[list(t) for t in b["loot"]]) for b in lw["bosses"]])
        move = x.get("shared") or []
        if move:
            stored = dict(zip(move[0::2], move[1::2]))
            best, shared = {}, None
            for b in w["bosses"]:
                if b["kind"] == "shared":
                    shared = b
                    continue
                kept = []
                for i, c in b["loot"]:
                    if i in stored:
                        best[i] = max(best.get(i, 0), c)
                    else:
                        kept.append([i, c])
                if len(kept) != len(b["loot"]) and not kept and b["kind"] != "trash":
                    b["in_shared"] = True
                b["loot"] = kept
            if shared is None:
                shared = {"kind": "shared", "name": "Shared", "loot": []}
                w["bosses"].append(shared)
            for i in move[0::2]:
                insert(shared["loot"], i, max(best.get(i, 0), stored[i]), order)
        for b in w["bosses"]:
            rk = record_key(b)
            look = (x.get("look") or {}).get(rk)
            if look:
                b["portrait"] = look
            drop = set((x.get("drop") or {}).get(rk) or ())
            if drop:
                b["loot"] = [t for t in b["loot"] if t[0] not in drop]
            add = (x.get("loot") or {}).get(rk) or []
            for i, c in zip(add[0::2], add[1::2]):
                insert(b["loot"], i, c, order)
        out.append(w)
    return out


def addon_record(w, x):
    """an instance as Instances.lua makes it for the views (the fields Data/Instances.lua had before
    the loot came from the library): w merged, x its extras"""
    rec = {"map": w["map"], "name": w["name"], "gfa": w.get("lfg") or [], "min": w.get("min"),
           "max": w.get("max"), "sizes": w.get("sizes") or [], "quests": x.get("quests") or [], "bosses": []}
    if w["kind"] == "raid":
        rec["raid"] = True
    if w["kind"] == "world":
        rec["world"] = True
    if x.get("floors"):
        rec["floors"] = x["floors"]
    for b in w["bosses"]:
        br = {"name": b["name"], "loot": [v for t in b["loot"] for v in t]}
        for src, dst in (("game_name", "gameName"), ("encounter", "enc"), ("lang", "lang"), ("creatures", "npc"), ("portrait", "look"),
                         ("seen", "seen"), ("in_shared", "inShared")):
            if b.get(src):
                br[dst] = b[src]
        if b["kind"] in ("rare", "trash", "shared", "chest"):
            br[b["kind"]] = True
        rec["bosses"].append(br)
    return rec


def load(repo=REPO, library=None):
    """The instances the addon shows (as addon_record() gives them), from the library's dataset (by
    default Libs/LibForeverLoot's) and the addon's Data/Instances.lua"""
    from verify_export import LuaData
    with open(library or os.path.join(repo, "Libs", "LibForeverLoot", "dataset", "forever-loot.json"),
              encoding="utf-8") as f:
        data = json.load(f)
    with open(os.path.join(repo, "Data", "Instances.lua"), encoding="utf-8") as f:
        ex = LuaData(f.read()).tables.get("InstanceExtras") or {}
    ex = {k: {f: (v if f in ("shared", "floors", "quests") else dict(v) if isinstance(v, dict) else {})
              for f, v in x.items()} for k, x in ex.items()}
    # (the items' quality as Instances.lua takes it, from Data/Items.lua: the dataset has only its own items')
    quality = {int(i): r.get("quality") for i, r in data["items"].items()}
    with open(os.path.join(repo, "Data", "Items.lua"), encoding="utf-8") as f:
        quality.update(LuaData(f.read()).tables.get("ItemQuality") or {})
    merged = merge(data["instances"], ex, quality)
    return [addon_record(w, ex.get(instance_key(w)) or {}) for w in merged]
