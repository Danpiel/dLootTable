# Readers for the data sources tools/build_data.py combines. Each one reads files that
# tools/fetch_sources.sh put in the cache folder; only the game's tables are fetched here, from
# wago.tools, when the cache lacks them.
#
#   Wago(cache)         the game client's tables (DB2) as CSV, for the build in BUILD
#   ForeverDB(folder)   Polestar's forever-db: quests, their links, NPCs, spawns (GPL-3.0)
#   EGLink(folder)      Efficient Games' EG Link output: observed loot, encounters, vendors,
#                       trainers and the server's quest records (CC BY 4.0)
#   PfQuest(folder)     pfQuest's vanilla database: drop chances from VMaNGOS (MIT; the values GPL)
#   OpenMapData(folder) OpenMap's dungeon map tiles and boss places (MIT)
import collections
import csv
import glob
import json
import os
import re
import time
import urllib.request

BUILD = "1.60.1.71346"
LOCALES = ["deDE", "esES", "esMX", "frFR", "itIT", "koKR", "ptBR", "ruRU", "zhCN", "zhTW"]


class Wago:
    def __init__(self, cache, build=BUILD):
        self.dir = os.path.join(cache, "db2")
        self.build = build
        os.makedirs(self.dir, exist_ok=True)
        self._rows = {}

    def rows(self, name, locale=None):
        key = (name, locale)
        if key in self._rows:
            return self._rows[key]
        path = os.path.join(self.dir, "%s-%s%s.csv" % (name, self.build, "-" + locale if locale else ""))
        if not os.path.exists(path) or os.path.getsize(path) < 100:
            url = "https://wago.tools/db2/%s/csv?build=%s%s" % (name, self.build, "&locale=" + locale if locale else "")
            req = urllib.request.Request(url, headers={"User-Agent": "dloottable-data/1"})
            data = urllib.request.urlopen(req, timeout=120).read()
            if data.startswith(b"{"):
                raise SystemExit("wago.tools has no %s for build %s: %s" % (name, self.build, data[:200]))
            with open(path, "wb") as f:
                f.write(data)
            time.sleep(0.3)
        with open(path, encoding="utf-8") as f:
            rows = list(csv.DictReader(f))
        self._rows[key] = rows
        return rows

    def by_id(self, name, locale=None):
        return {int(r["ID"]): r for r in self.rows(name, locale)}


class ForeverDB:
    def __init__(self, folder):
        self.dir = os.path.join(folder, "data")
        if not os.path.isdir(self.dir):
            raise SystemExit("forever-db: no data folder in %s" % folder)
        with open(os.path.join(folder, "index.json"), encoding="utf-8") as f:
            self.index = json.load(f)

    def table(self, name):
        with open(os.path.join(self.dir, name + ".jsonl"), encoding="utf-8") as f:
            return [json.loads(line) for line in f if line.strip()]


class EGLink:
    """Every build's files of one dataset, both products (the beta's and the live game's)."""

    def __init__(self, folder):
        self.dir = os.path.join(folder, "data")
        if not os.path.isdir(self.dir):
            raise SystemExit("EG Link: no data folder in %s" % folder)

    def files(self, dataset):
        out = []
        for product in ("wow_classic_beta", "wowf"):
            for path in glob.glob(os.path.join(self.dir, product, "*", dataset + ".json")):
                build = os.path.basename(os.path.dirname(path))
                out.append((product, tuple(int(p) for p in build.split(".")), path))
        out.sort()
        return [p for _, _, p in out]

    def load(self, dataset):
        for path in self.files(dataset):
            with open(path, encoding="utf-8") as f:
                yield json.load(f)


# (an entry with nothing in it is "  [17] = {}," on one line: only the multi-line ones match)
LUA_ENTRY = re.compile(r"^  \[(\d+)\] = \{\n(.*?)^  \},?$", re.S | re.M)
LUA_GROUP = re.compile(r'\["(\w)"\] = \{(.*?)\}', re.S)
LUA_PAIR = re.compile(r"\[(\d+)\] = ([0-9.]+)")


class PfQuest:
    """pfQuest's vanilla items and reference loot: { item: { "U": {unit: chance}, "O": ..., "V": ..., "R": {ref: chance} } }"""

    def __init__(self, folder):
        self.items = self._read(os.path.join(folder, "items.lua"))
        self.refloot = self._read(os.path.join(folder, "refloot.lua"))

    @staticmethod
    def _read(path):
        with open(path, encoding="utf-8") as f:
            text = f.read()
        out = {}
        for m in LUA_ENTRY.finditer(text):
            entry = {}
            for g in LUA_GROUP.finditer(m.group(2)):
                entry[g.group(1)] = {int(k): float(v) for k, v in LUA_PAIR.findall(g.group(2))}
            if entry:
                out[int(m.group(1))] = entry
        return out

    def loot_by_unit(self):
        """unit -> { item: chance } (chance in percent; 0: an equal share of a loot group, not given)"""
        units = collections.defaultdict(dict)
        refs = collections.defaultdict(dict)
        for item, e in self.items.items():
            for unit, chance in e.get("U", {}).items():
                units[unit][item] = max(units[unit].get(item, 0), chance)
            for ref, chance in e.get("R", {}).items():
                refs[ref][item] = chance
        for ref, e in self.refloot.items():
            for unit in e.get("U", {}):
                for item, chance in refs.get(ref, {}).items():
                    units[unit].setdefault(item, chance)
        return units

    def vendors_of(self, item):
        return list(self.items.get(item, {}).get("V", {}).keys())

    def droppers_of(self, item):
        return self.items.get(item, {}).get("U", {})


class OpenMapData:
    """OpenMap's Data/Forever: Blizzard's map tiles per dungeon floor, and where bosses are on them."""

    def __init__(self, folder):
        self.dir = folder

    def _text(self, name):
        with open(os.path.join(self.dir, name), encoding="utf-8") as f:
            return f.read()

    def dungeon_maps(self):
        text = self._text("DungeonMaps.lua")
        out = {}
        for m in re.finditer(r"^\t\[(\d+)\] = \{[^\n]*\n(.*?)^\t\},", text, re.S | re.M):
            floors = []
            for f in re.finditer(r"\{ tiles = \{ ([\d, ]+) \}(.*?)\},?\n", m.group(2)):
                tiles = [int(t) for t in f.group(1).split(",")]
                name = re.search(r'name = "((?:[^"\\]|\\.)*)"', f.group(2))
                wing = re.search(r'wing = "((?:[^"\\]|\\.)*)"', f.group(2))
                floors.append({"tiles": tiles, "name": name and name.group(1), "wing": wing and wing.group(1)})
            out[int(m.group(1))] = floors
        return out

    def boss_places(self):
        """map -> { boss: (floor, x, y, look, source note) } (look: a CreatureDisplayInfo ID, or None)"""
        text = self._text("DungeonBosses.lua")
        out = {}
        for m in re.finditer(r"^\t\[(\d+)\] = \{[^\n]*\n(.*?)^\t\},", text, re.S | re.M):
            places = {}
            for b in re.finditer(r'\["((?:[^"\\]|\\.)*)"\] = \{ (\d+), ([\d.]+), ([\d.]+)(?:, (\d+))? \},(?: -- (.*))?', m.group(2)):
                look = int(b.group(5)) if b.group(5) else None
                places[b.group(1)] = (int(b.group(2)), float(b.group(3)), float(b.group(4)), look, b.group(6) or "")
            out[int(m.group(1))] = places
        return out
