#!/usr/bin/env python3
# Reads what WoW Forever's own tables lack from a game install's caches into tools/hotfixes.json:
#   - the dungeon encounters the server adds by hotfix (Cache/ADB/<locale>/DBCache.bin), the new
#     raids' bosses among them, which the client build's DungeonEncounter table (wago.tools) has not;
#   - the creatures of the same names (Cache/WDB/<locale>/creaturecache.wdb), so the addon can show
#     a boss's name in the player's language where the hotfix gave only one.
# tools/build_data.py reads hotfixes.json; it is kept in the repo so the data can be rebuilt without
# the game's caches (the game clears them now and then).
#
# usage: python tools/read_hotfixes.py "E:/World of Warcraft/_forever_" [-o tools/hotfixes.json]
import argparse
import json
import os
import re
import struct

HERE = os.path.dirname(os.path.abspath(__file__))

# DBCache.bin's table hashes (the hotfix rows carry the table's hash, not its name).
DUNGEON_ENCOUNTER = 0xFB6E72FC


def dbcache(path):
    """(table hash, record ID, status, data) of each hotfix row, in the file's order (version 9)"""
    b = open(path, "rb").read()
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


def main():
    ap = argparse.ArgumentParser(description="Read the game's hotfixed dungeon encounters")
    ap.add_argument("game", help="the client's folder, e.g. E:/World of Warcraft/_forever_")
    ap.add_argument("-o", "--out", default=os.path.join(HERE, "hotfixes.json"))
    ap.add_argument("--maps", default="2981,3052", help="the maps whose encounters to keep (comma separated)")
    args = ap.parse_args()
    maps = {int(m) for m in args.maps.split(",") if m}

    result = {"DungeonEncounter": {}, "creatures": {}}
    adb = os.path.join(args.game, "Cache", "ADB")
    for loc in sorted(os.listdir(adb)):
        path = os.path.join(adb, loc, "DBCache.bin")
        if not os.path.exists(path):
            continue
        rows = [r for r in encounters(path).values() if r["MapID"] in maps]
        if not rows:
            continue
        rows.sort(key=lambda r: r["ID"])
        result["DungeonEncounter"][loc] = rows
        wdb = os.path.join(args.game, "Cache", "WDB", loc, "creaturecache.wdb")
        if os.path.exists(wdb):
            found = {}
            for cid, name in creatures(wdb).items():
                if any(Names(name, r["Name_lang"]) for r in rows):
                    found[str(cid)] = name
            result["creatures"][loc] = dict(sorted(found.items(), key=lambda t: int(t[0])))
        print("%s: %d encounters, %d creatures" % (loc, len(rows), len(result["creatures"].get(loc, {}))))

    with open(args.out, "w", encoding="utf-8", newline="\n") as f:
        json.dump(result, f, ensure_ascii=False, indent=1, sort_keys=True)
        f.write("\n")
    print("wrote " + args.out)


if __name__ == "__main__":
    main()
