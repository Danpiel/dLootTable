#!/usr/bin/env python3
# The recipes' reagents the server changes by hotfix: read from a DBCache.bin (tools/read_hotfixes.py),
# they win over the client build's SpellReagents in the build (tools/build_data.py) and in the check
# (tools/verify_export.py) alike, and neither counts an item with count 0.
#
# usage: python3 tests/test_hotfixes.py
import contextlib
import io
import os
import struct
import sys
import tempfile
import types
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "tools"))
import build_data  # noqa: E402
import read_hotfixes  # noqa: E402
import verify_export  # noqa: E402

TITANS = [17635, 8846, 20, 13423, 6, 13468, 1, 8925, 1]


def row(spell, *pairs):
    items, counts = (list(pairs[k::2]) + [0] * 8 for k in (0, 1))
    return struct.pack("<i8i8h8h8B", spell, *items[:8], *counts[:8], *[0] * 16)


def cache(path, rows):
    """a DBCache.bin of (push, table, record ID, status, data)"""
    with open(path, "wb") as f:
        f.write(b"XFTH" + struct.pack("<II", 9, 71427) + bytes(32))
        for push, table, rec, status, data in rows:
            f.write(b"XFTH" + struct.pack("<iiIIIiB3x", 91, push, 0, table, rec, len(data), status) + data)


def client(rec, spell, *pairs):
    """a row of wago.tools' SpellReagents CSV"""
    items, counts = (list(pairs[k::2]) + [0] * 8 for k in (0, 1))
    return dict({"ID": str(rec), "SpellID": str(spell)}, **{"Reagent_%d" % i: str(items[i]) for i in range(8)},
                **{"ReagentCount_%d" % i: str(counts[i]) for i in range(8)})


class Hotfixes(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = tmp.name
        self.path = os.path.join(self.dir, "DBCache.bin")

    def read(self, *rows):
        cache(self.path, rows)
        return read_hotfixes.reagent_rows(self.path)

    def test_rows(self):
        t = read_hotfixes.SPELL_REAGENTS
        self.assertEqual(self.read(
            (1, t, 20500, 1, row(17635, 8846, 25, 13423, 8)), (2, t, 20500, 1, row(*TITANS)),   # the later wins
            (2, 0x1234, 20501, 1, b"another table's"),
            (2, t, 7, 1, row(70, 1, 2)), (3, t, 7, 3, b""),    # the hotfix taken back: the client's row stands
            (3, t, 8, 2, b""),                                 # the row removed
        ), {20500: TITANS, 8: None})

    def test_another_layout_stops(self):
        with self.assertRaises(SystemExit):
            self.read((1, read_hotfixes.SPELL_REAGENTS, 1, 1, row(1, 2, 3) + b"\0\0\0\0"))

    def test_merge_keeps_no_old_rows(self):
        out = os.path.join(self.dir, "hotfixes.json")
        cache(self.path, [(1, read_hotfixes.SPELL_REAGENTS, 20500, 1, row(*TITANS))])
        result, items = read_hotfixes.load(out)
        result["SpellReagents"] = {1: [10, 11, 12]}    # (a hotfix the client build has taken in since)
        with contextlib.redirect_stdout(io.StringIO()):
            read_hotfixes.merge(result, items, self.path, "enUS", set())
            read_hotfixes.write(result, items, out)
        self.assertEqual(read_hotfixes.load(out)[0]["SpellReagents"], {20500: TITANS})

    def test_build_and_check_agree(self):
        rows = [client(20500, 17635, 8846, 30, 13423, 10, 13468, 1, 8925, 1),    # cut by a hotfix
                client(5, 1257400, 4305, 6, 2842, 1, 11082, 0),                  # (count 0: asked no more)
                client(8, 80, 1, 2)]                                             # removed by a hotfix
        hot = {"20500": TITANS, "8": None, "9": [90, 3, 4, 5, 0]}                # (9: the server's own)
        wago = types.SimpleNamespace(rows=lambda table: rows)
        built = build_data.Builder.spell_reagents(types.SimpleNamespace(wago=wago, hot={"SpellReagents": hot}))
        self.assertEqual(built, {17635: TITANS[1:], 1257400: [4305, 6, 2842, 1], 90: [3, 4]})
        bz = verify_export.Blizzard(self.dir, "1.60.1.71427", None)
        bz.w = types.SimpleNamespace(by_id=lambda table, locale=None: {int(r["ID"]): r for r in rows})
        bz.hot_reagents = {int(k): v for k, v in hot.items()}
        for spell in (17635, 1257400, 80, 90):
            self.assertEqual([x for pair in bz.reagents(spell) for x in pair], built.get(spell, []), spell)


if __name__ == "__main__":
    unittest.main()
