#!/usr/bin/env python3
# Chain Reaction's game data (tools/sources.py CRData): only WoW Forever's builds that wago.tools lists
# are read, and it fills in only what EG Link leaves out (GameCaches); the recipes' colours and the
# vendors' prices it gives (tools/build_data.py).
#
# usage: python3 tests/test_crdata.py
import contextlib
import io
import json
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "tools"))
import build_data  # noqa: E402
import sources  # noqa: E402

LISTED, UNLISTED, OLD = "1.60.1.99990", "1.60.1.99991", "1.60.1.1"


def write(root, product, build, dataset, data, meta=None):
    folder = os.path.join(root, "data", product, build)
    os.makedirs(folder, exist_ok=True)
    m = {"dataset": dataset, "product": product, "clientBuild": build, "schemaVersion": 1, "license": "MIT"}
    m.update(meta or {})
    with open(os.path.join(folder, dataset + ".json"), "w", encoding="utf-8") as f:
        json.dump(dict(data, meta=m), f)


class Folder:
    """an EG Link-like folder of datasets (load: every file's, as EGLink.load)"""

    def __init__(self, files):
        self.files = files

    def load(self, dataset):
        return iter(self.files.get(dataset, []))


class Builds(unittest.TestCase):
    def read(self, answer, cached=None):
        """CRData over a folder with a build wago.tools lists, one it doesn't, an old one and another
        product's; answer: what wago.tools' list of builds answers (an exception: none)"""
        self.root = tempfile.mkdtemp()
        for product, build in (("wowf", LISTED), ("wowf", UNLISTED), ("wowf", OLD), ("wow", LISTED)):
            write(self.root, product, build, "loot", {"sources": {"npc:1": {"windows": 1}}})
        if cached is not None:
            with open(os.path.join(self.root, sources.BUILDS_FILE), "w", encoding="utf-8") as f:
                json.dump({"wowf": [{"version": b} for b in cached]}, f)
            os.utime(os.path.join(self.root, sources.BUILDS_FILE), (0, 0))

        def fetch(url, timeout=60, waits=()):
            if isinstance(answer, Exception):
                raise answer
            return json.dumps(answer).encode()
        with mock.patch("sources.fetch", fetch), contextlib.redirect_stderr(io.StringIO()):
            return sources.CRData(self.root, self.root)

    def test_listed_only(self):
        cr = self.read({"wowf": [{"version": LISTED}, {"version": OLD}], "wow": [{"version": UNLISTED}]})
        self.assertEqual(cr.taken, [OLD, LISTED])
        self.assertEqual(sorted(b for b, _ in cr.skipped), ["wow/" + LISTED, "wowf/" + UNLISTED])
        self.assertEqual(len(list(cr.load("loot"))), 2)

    def test_offline(self):
        # (not older than BUILD, BUILD's major and minor: the old one is left out)
        cr = self.read(TimeoutError("timed out"))
        self.assertEqual(cr.taken, [LISTED, UNLISTED])
        self.assertIn("offline", "\n".join(cr.summary()))

    def test_offline_with_last_list(self):
        cr = self.read(OSError("no network"), cached=[OLD])
        self.assertEqual(cr.taken, [OLD, LISTED, UNLISTED])

    def test_meta_disagrees(self):
        cr = self.read({"wowf": [{"version": LISTED}]})
        write(self.root, "wowf", LISTED, "vendors", {"vendors": {}}, {"product": "wow"})
        write(self.root, "wowf", LISTED, "npcs", {"npcs": {}}, {"clientBuild": OLD})
        write(self.root, "wowf", LISTED, "trainers", {"trainers": {}}, {"schemaVersion": 2})
        write(self.root, "wowf", LISTED, "recipes", {"recipes": {}}, {"license": "CC BY 4.0"})
        write(self.root, "wowf", LISTED, "items", {"items": {}})
        with contextlib.redirect_stderr(io.StringIO()):
            for dataset in ("vendors", "npcs", "trainers", "recipes"):
                self.assertEqual(list(cr.load(dataset)), [], dataset)
            self.assertEqual(len(list(cr.load("items"))), 1)

    def test_none(self):
        cr = sources.CRData(None)
        self.assertEqual((cr.taken, cr.files("loot"), list(cr.load("loot"))), ([], [], []))


class Caches(unittest.TestCase):
    def caches(self):
        eg = Folder({
            "creature_details.enUS": [{"creatures": {"1": {"name": "Hogger", "classification": 1}}}],
            "object_details.enUS": [{"objects": {"5": {"name": "Chest"}}}],
            # (a side, then a later build's record without one: the side stays)
            "npcs": [{"npcs": {"1": {"side": "Alliance", "positions": [{"instance": 0, "uiMap": 1429, "mapX": 0.1, "mapY": 0.2}]},
                               "2": {}}},
                     {"npcs": {"1": {}}}],
        })
        cr = Folder({
            "creatures": [{"creatures": {"1": {"name": "Not Hogger", "classifications": ["rare"],
                                               "classificationCounts": {"rare": 3}},
                                         "3": {"name": "Fixture", "classifications": ["elite", "rare"],
                                               "classificationCounts": {"elite": 1, "rare": 4}},
                                         "4": {"names": {"ruRU": "Тест"}}}}],
            "npcs": [{"npcs": {"1": {"side": "Horde", "positions": [{"instance": 0, "uiMap": 1429, "mapX": 0.9, "mapY": 0.9}]},
                               "2": {"side": "Horde"},
                               "3": {"side": "Horde", "positions": [{"instance": 1, "uiMap": 1411, "mapX": 0.5, "mapY": 0.5}]}},
                      "objects": {"5": {"name": "Not a Chest"}, "6": {"name": "Box"}}}],
        })
        return sources.GameCaches(eg, cr)

    def test_names_fill_in_only(self):
        c = self.caches()
        self.assertEqual(c.table("npc"), [{"id": 1, "name": "Hogger", "rank": 1}, {"id": 3, "name": "Fixture", "rank": 4}])
        self.assertEqual(c.table("object"), [{"id": 5, "name": "Chest"}, {"id": 6, "name": "Box"}])

    def test_sides(self):
        # (EG Link's side stays, its "neither" too; Chain Reaction's only for one EG Link never talked to)
        self.assertEqual(self.caches().sides(), {1: 1, 2: 0, 3: 2})

    def test_places(self):
        p = self.caches().places()
        self.assertEqual(p[("npc", 1)], [(0, 1429, 0.1, 0.2)])
        self.assertEqual(p[("npc", 3)], [(1, 1411, 0.5, 0.5)])


class Recipes(unittest.TestCase):
    def test_colours(self):
        seen = {"200": {"optimal": 2}, "219": {"optimal": 1}, "220": {"medium": 1}, "239": {"easy": 1},
                "259": {"easy": 3}, "260": {"trivial": 1}}
        self.assertEqual(build_data.colour_ranks(seen), (220, 260))
        # (a gap: where it turns isn't known)
        self.assertEqual(build_data.colour_ranks(dict(seen, **{"219": {}})), (None, 260))
        # (two colours at one rank, an earlier colour higher up: nothing)
        self.assertEqual(build_data.colour_ranks(dict(seen, **{"220": {"medium": 1, "optimal": 1}})), (None, None))
        self.assertEqual(build_data.colour_ranks(dict(seen, **{"250": {"optimal": 1}})), (None, None))
        # (easy right after optimal: yellow isn't seen)
        self.assertEqual(build_data.colour_ranks({"10": {"optimal": 1}, "11": {"easy": 1}}), (None, None))

    def test_signature(self):
        self.assertEqual(build_data.Builder.reagent_signature("2589x2,2592x1"), {2589: 2, 2592: 1})
        self.assertIsNone(build_data.Builder.reagent_signature("2589"))

    def test_costs(self):
        self.assertEqual(build_data.cr_costs({"costs": {"4": 100}, "prices": {"4": {"5": 9}}}), {4: 100})
        # (no costs: the price seen most, a tie the higher)
        self.assertEqual(build_data.cr_costs({"prices": {"4": {"90": 2, "100": 2, "80": 1}, "5": {"95": 1}}}),
                         {4: 100, 5: 95})


class Looks(unittest.TestCase):
    def test_looks(self):
        """the look seen most, over all files; nothing from broken ones"""
        root = tempfile.mkdtemp()
        write(root, "wowf", LISTED, "creatures", {"creatures": {
            "7": {"displays": {"903": 2, "604": 3}}, "8": {"displays": {"5": 1, "4": 1}}, "9": {"name": "x"},
            "10": {"displays": {"x": 1, "3": -1}}}})
        write(root, "wowf", LISTED, "encounters", {"encounters": {"3490": {"displays": {"13031": 1}}}})
        with mock.patch("sources.fetch", lambda *a, **k: json.dumps({"wowf": [{"version": LISTED}]}).encode()):
            cr = sources.CRData(root, root)
        self.assertEqual(cr.displays(), {7: 604, 8: 4})
        self.assertEqual(cr.boss_displays(), {3490: 13031})


if __name__ == "__main__":
    unittest.main()
