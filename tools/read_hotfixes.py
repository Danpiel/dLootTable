#!/usr/bin/env python3
# Reads what WoW Forever's own tables lack from a game install's caches into tools/hotfixes.json:
#   - the dungeon encounters the server adds by hotfix (Cache/ADB/<locale>/DBCache.bin), the new
#     raids' bosses among them, which the client build's DungeonEncounter table (wago.tools) has not;
#   - the creatures of the same names (Cache/WDB/<locale>/creaturecache.wdb), so the addon can show
#     a boss's name in the player's language where the hotfix gave only one;
#   - the item rows the server adds or changes by hotfix (ItemSparse), the items the client build's
#     table hasn't among them: their set, quality, levels, classes, faction (the spec variants of
#     the Dungeon Set 2 pieces are only there);
#   - what the recipes ask for where the server adds or changes it by hotfix (SpellReagents): the
#     client build's table keeps the old amounts (the flasks' 30 herbs, 20 since 2026-12-11).
# tools/build_data.py reads hotfixes.json; it is kept in the repo so the data can be rebuilt without
# the game's caches (the game clears them now and then).
#
# Without the game: --raidbots takes the newest hotfix cache raidbots has verified for WoW Forever
# (www.raidbots.com/api/dbcache/verified, an English client's, updated every few hours), --dbcache a
# DBCache.bin at hand. Either is merged into the hotfixes.json there is: its language's encounters
# and the item rows are replaced by the cache's, the other languages' encounters and the creatures
# (the game's creature caches only) kept as they were. The recipes' reagents are the cache's alone:
# a row it no longer has is in the client build's table by then, and an old one would hide it.
#
# usage: python tools/read_hotfixes.py "E:/World of Warcraft/_forever_" [-o tools/hotfixes.json]
#        python tools/read_hotfixes.py --raidbots [--build 1.60.1.71346] [-o tools/hotfixes.json]
#        python tools/read_hotfixes.py --dbcache DBCache.bin [--locale enUS] [-o tools/hotfixes.json]
import argparse
import json
import os
import re
import struct
import tempfile
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))

# DBCache.bin's table hashes (the hotfix rows carry the table's hash, not its name).
DUNGEON_ENCOUNTER = 0xFB6E72FC
ITEM_SPARSE = 0x919BE54E
SPELL_REAGENTS = 0xAB66C99F

# ItemSparse's fields kept, as (name, offset from the row's end, struct format): its strings come
# first, so the fixed fields after them sit at the same distance from the end in every row (checked
# against the client build's table; tools/build_data.py reads them in this order).
ITEM_FIELDS = (
    ("ItemSet", 36, "<H"), ("MinFactionID", 28, "<H"), ("MinReputation", 138, "<i"),
    ("ItemLevel", 22, "<H"), ("AllowableClass", 20, "<h"), ("RequiredPVPRank", 5, "<b"),
    ("RequiredLevel", 4, "<b"), ("InventoryType", 3, "<b"), ("OverallQualityID", 2, "<b"),
    ("StartQuestID", 278, "<i"), ("RequiredHoliday", 50, "<i"),
)

# SpellReagents' row: SpellID, Reagent[8], ReagentCount[8], ReagentReCraftCount[8], ReagentSource[8].
REAGENTS_ROW = struct.Struct("<i8i8h8h8B")


def dbcache(path):
    """(table hash, record ID, status, data) of each hotfix row, in the file's order (version 9). The
    status: 1 the row as it is now, 2 the row is gone, 3 the hotfix is (the client's own row stands),
    4 the server doesn't say"""
    with open(path, "rb") as f:
        b = f.read()
    if b[:4] != b"XFTH":
        raise SystemExit("%s: not a DBCache.bin" % path)
    off = 44  # magic, version, build, 32 bytes of verification hash
    while off + 32 <= len(b):
        if b[off:off + 4] != b"XFTH":
            raise SystemExit("%s: lost the rows at %d" % (path, off))
        _region, _push, _unique, table, rec, size = struct.unpack_from("<iiIIIi", b, off + 4)
        yield table, rec, b[off + 28], b[off + 32:off + 32 + size]
        off += 32 + size


def encounters(path):
    """the DungeonEncounter rows a hotfix adds or changes, by ID (status 1; a later row wins)"""
    out = {}
    for table, rec, status, data in dbcache(path):
        if table != DUNGEON_ENCOUNTER:
            continue
        if status != 1 or not data:
            out.pop(rec, None)
            continue
        name, rest = data.split(b"\0", 1)
        # ID, MapID, OrderIndex, CompleteWorldStateID, Bit, Flags, SpellIconFileID, DifficultyID, ...
        rid, mid, order, _ws, _bit, flags, _icon, diff = struct.unpack_from("<iiiibhib", rest, 0)
        out[rid] = {"ID": rid, "MapID": mid, "OrderIndex": order, "DifficultyID": diff, "Flags": flags,
                    "Name_lang": name.decode("utf-8")}
    return out


def item_rows(path):
    """the ItemSparse rows a hotfix adds, changes or removes, by ID: [the ITEM_FIELDS' values], or None
    for one it removes (a later row wins)"""
    out = {}
    longest = max(k for _, k, _ in ITEM_FIELDS)
    for table, rec, status, data in dbcache(path):
        if table != ITEM_SPARSE:
            continue
        if status != 1 or not data:
            out[rec] = None
            continue
        if len(data) < longest:
            raise SystemExit("%s: item %d's row is too short (%d bytes)" % (path, rec, len(data)))
        out[rec] = [struct.unpack_from(fmt, data, len(data) - k)[0] for _, k, fmt in ITEM_FIELDS]
    return out


def items(path):
    """the ItemSparse rows a hotfix adds or changes, by ID: [the ITEM_FIELDS' values] (a later row
    wins; a row that removes one drops it)"""
    return {k: v for k, v in item_rows(path).items() if v is not None}


def reagent_rows(path):
    """the SpellReagents rows a hotfix adds, changes or removes, by ID: [spell, item, count, item,
    count, ...], or None for one it removes (a later row wins)"""
    out = {}
    for table, rec, status, data in dbcache(path):
        if table != SPELL_REAGENTS:
            continue
        if status == 1 and data:
            if len(data) != REAGENTS_ROW.size:
                raise SystemExit("%s: SpellReagents row %d has %d bytes, not %d: the table changed" % (
                    path, rec, len(data), REAGENTS_ROW.size))
            spell, *rest = REAGENTS_ROW.unpack(data)
            out[rec] = [spell] + [x for i in range(8) if rest[i] for x in (rest[i], rest[8 + i])]
        elif status == 2:
            out[rec] = None
        else:
            out.pop(rec, None)
    return out


def newest_push(path):
    """the newest hotfix push a cache has rows of: of two caches, the one with the higher is the newer"""
    with open(path, "rb") as f:
        b = f.read()
    newest, off = -1, 44
    while off + 32 <= len(b):
        newest = max(newest, struct.unpack_from("<i", b, off + 8)[0])
        off += 32 + struct.unpack_from("<i", b, off + 24)[0]
    return newest


RAIDBOTS = "https://www.raidbots.com/api/dbcache/verified"
AGENT = "dloottable-data-build/1.0"


def raidbots(build=None):
    """the URL of the newest hotfix cache raidbots has verified for WoW Forever, of the client build
    given ("1.60.1.71346" or 71346) or an older one, and its build and push count"""
    req = urllib.request.Request(RAIDBOTS, headers={"User-Agent": AGENT})
    with urllib.request.urlopen(req, timeout=60) as r:
        rows = json.load(r)["data"]
    limit = int(str(build).split(".")[-1]) if build else None
    rows = [x for x in rows if x.get("version") == "forever" and x.get("verified")
            and (limit is None or int(x["build"]) <= limit)]
    if not rows:
        raise SystemExit("raidbots has no WoW Forever hotfix cache%s" % (" for build %s" % build if build else ""))
    best = max(rows, key=lambda x: x["created"])
    return best["url"], best["build"], best.get("pushIds")


def download(url, path):
    req = urllib.request.Request(url, headers={"User-Agent": AGENT})
    with urllib.request.urlopen(req, timeout=300) as r, open(path, "wb") as f:
        while True:
            chunk = r.read(1 << 20)
            if not chunk:
                break
            f.write(chunk)


def creatures(path):
    """creature ID -> name, from the creature cache (its record's first string)"""
    b = open(path, "rb").read()
    if b[:4] != b"BOMW":
        raise SystemExit("%s: not a creature cache" % path)
    out = {}
    off = 24
    while off + 8 <= len(b):
        cid, size = struct.unpack_from("<Ii", b, off)
        if size <= 0:
            break
        m = re.search(rb"[^\x00-\x1f]{2,}", b[off + 8:off + 8 + size])
        if m:
            out[cid] = m.group(0).decode("utf-8", "replace")
        off += 8 + size
    return out


AND = re.compile(r"\s+(?:and|und|et|y|e|и|&)\s+")


def Names(creature, encounter):
    """whether a creature is (one of) the encounter's: named as it, as its first word ("Kathris"
    for "Kathris the Possessed"), or, for an encounter of two ("Sylvestra and Blightstorm"), named
    as one of them ("Sylvestra Duskwhisper")"""
    c, e = creature.lower(), encounter.lower()
    if c == e or c == e.split(" ")[0]:
        return True
    parts = AND.split(e)
    return len(parts) > 1 and any(c == p or c.startswith(p + " ") for p in parts)


def from_game(game, maps):
    """every language's encounters, creatures and items, as a game install's caches have them, and
    the newest cache's reagents"""
    result = {"DungeonEncounter": {}, "creatures": {}, "SpellReagents": {}}
    hot_items = {}
    newest = None
    adb = os.path.join(game, "Cache", "ADB")
    for loc in sorted(os.listdir(adb)):
        path = os.path.join(adb, loc, "DBCache.bin")
        if not os.path.exists(path):
            continue
        # (an item's numbers are every language's: a language's cache adds the items the ones before lacked)
        found = items(path)
        hot_items.update({k: v for k, v in found.items() if k not in hot_items})
        print("%s: %d items" % (loc, len(found)))
        # (reagents are every language's too, but change: a language not played for a while has old ones)
        push = newest_push(path)
        if newest is None or push > newest:
            newest = push
            result["SpellReagents"] = reagent_rows(path)
        rows = [r for r in encounters(path).values() if r["MapID"] in maps]
        if not rows:
            continue
        rows.sort(key=lambda r: r["ID"])
        result["DungeonEncounter"][loc] = rows
        wdb = os.path.join(game, "Cache", "WDB", loc, "creaturecache.wdb")
        if os.path.exists(wdb):
            found = {}
            for cid, name in creatures(wdb).items():
                if any(Names(name, r["Name_lang"]) for r in rows):
                    found[str(cid)] = name
            result["creatures"][loc] = dict(sorted(found.items(), key=lambda t: int(t[0])))
        print("%s: %d encounters, %d creatures" % (loc, len(rows), len(result["creatures"].get(loc, {}))))
    return result, hot_items


def merge(result, hot_items, path, loc, maps):
    """one language's DBCache.bin over what there is: its encounters replace the language's, its item
    rows (added, changed, removed) the items', its reagents all there were"""
    rows = sorted((r for r in encounters(path).values() if r["MapID"] in maps), key=lambda r: r["ID"])
    if rows:
        result["DungeonEncounter"][loc] = rows
    added = removed = 0
    for k, v in item_rows(path).items():
        if v is None:
            removed += k in hot_items
            hot_items.pop(k, None)
        else:
            added += k not in hot_items
            hot_items[k] = v
    result["SpellReagents"] = reagent_rows(path)
    print("%s %s: %d encounters, %d items (%d new, %d removed), %d rows of reagents" % (
        os.path.basename(path), loc, len(rows), len(hot_items), added, removed, len(result["SpellReagents"])))


def load(path):
    """what a hotfixes.json holds: (the encounters, creatures and reagents, the items)"""
    if not os.path.exists(path):
        return {"DungeonEncounter": {}, "creatures": {}, "SpellReagents": {}}, {}
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    hot_items = {int(k): v for k, v in data.pop("ItemSparse", {}).items()}
    data.setdefault("DungeonEncounter", {})
    data.setdefault("creatures", {})
    data["SpellReagents"] = {int(k): v for k, v in data.get("SpellReagents", {}).items()}
    return data, hot_items


def write(result, hot_items, path):
    # (the items and reagents last, one a line: [ITEM_FIELDS' values], [spell, item, count, ...])
    rest = {k: v for k, v in result.items() if k != "SpellReagents"}
    text = json.dumps(rest, ensure_ascii=False, indent=1, sort_keys=True)[:-2]
    for table, rows in (("ItemSparse", hot_items), ("SpellReagents", result["SpellReagents"])):
        text += ',\n "%s": {\n' % table + ",\n".join('  "%d": %s' % (k, json.dumps(v)) for k, v in sorted(rows.items())) + "\n }"
    text += "\n}"
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text + "\n")
    print("wrote " + path)


def main():
    ap = argparse.ArgumentParser(description="Read the game's hotfixed dungeon encounters, items and reagents")
    ap.add_argument("game", nargs="?", help="the client's folder, e.g. E:/World of Warcraft/_forever_")
    ap.add_argument("-o", "--out", default=os.path.join(HERE, "hotfixes.json"))
    ap.add_argument("--maps", default="2981,3052", help="the maps whose encounters to keep (comma separated)")
    ap.add_argument("--raidbots", action="store_true",
                    help="merge in the newest hotfix cache raidbots has verified for WoW Forever")
    ap.add_argument("--build", help="with --raidbots: the client build (its cache or an older one's)")
    ap.add_argument("--dbcache", help="merge in this DBCache.bin")
    ap.add_argument("--locale", default="enUS", help="the language of --dbcache's cache (raidbots': enUS)")
    args = ap.parse_args()
    maps = {int(m) for m in args.maps.split(",") if m}
    if not (args.game or args.raidbots or args.dbcache):
        ap.error("give the game's folder, --raidbots or --dbcache")

    if args.game:
        result, hot_items = from_game(args.game, maps)
    else:
        result, hot_items = load(args.out)
    if args.dbcache:
        merge(result, hot_items, args.dbcache, args.locale, maps)
    if args.raidbots:
        url, build, pushes = raidbots(args.build)
        print("raidbots: build %s, %s hotfix pushes" % (build, pushes))
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "DBCache.bin")
            download(url, path)
            merge(result, hot_items, path, "enUS", maps)
    write(result, hot_items, args.out)


if __name__ == "__main__":
    main()
