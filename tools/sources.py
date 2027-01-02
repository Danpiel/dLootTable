# Readers for the data sources tools/build_data.py combines. Each one reads files that
# tools/fetch_sources.sh put in the cache folder; only the game's tables are fetched here, from
# wago.tools, when the cache lacks them.
#
#   Wago(cache, build)  the game client's tables (DB2) as CSV, for one build (newest_build: the
#                       newest one wago.tools has)
#   EGLink(folder)      Efficient Games' EG Link output: observed loot, encounters, vendors,
#                       trainers, the server's quest records and creatures' looks (CC BY 4.0)
#   CRData(folder)      Chain Reaction's game data: what the guild's players' Chain Reaction Companion
#                       recorded in WoW Forever, merged by cr.danpiel.net, laid out as EG Link's output:
#                       loot, kills, encounters, creatures, vendors, trainers, quest givers and turn-ins,
#                       recipes, items (MIT). Only WoW Forever's builds that wago.tools lists.
#   GameCaches(eg, cr)  the creatures' and objects' names and ranks as players' game caches had them,
#                       and where players saw them (EG Link; Chain Reaction's data where it has none)
#   OpenMapData(folder) OpenMap's dungeon map tiles and boss places (MIT)
#   ATT(folder)         AllTheThings' database for WoW Forever: what the bosses drop, the quests, the
#                       vendors (MIT)
#   QuestieTraces(folder) QuestieDB's WoW Forever item traces: which creatures and objects players saw
#                       each item drop from (no licence: the facts only, credited)
#   map_frames(cache)   where each dungeon floor's picture lies in the world (the game's tables)
#
# No private-server emulator's data (CMaNGOS, VMaNGOS, TrinityCore) is read, nor anything built from
# it (pfQuest's database, forever-db).
import collections
import csv
import glob
import http.client
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request

# The build the data was last built from by hand: newest_build's answer when wago.tools has no newer
# one, and never an older one than this.
BUILD = "1.60.1.71346"
PRODUCT = "wowf"
USER_AGENT = "dLootTable data build"
# (WoW Forever's client has the dungeons' floor pictures but not where in the world they lie; MoP
# Classic's tables still frame the same pictures, the client OpenMap takes its dungeon tiles from)
FRAMES_BUILD = "5.5.4.71317"
# (Classic Era's client: the rows of items WoW Forever's client ships none of, such as Season of
# Discovery's schematics, for the skill their recipes are learnt at)
ERA_BUILD = "1.15.9.71313"
LOCALES = ["deDE", "esES", "esMX", "frFR", "itIT", "koKR", "ptBR", "ruRU", "zhCN", "zhTW"]


class NotThere(SystemExit):
    """wago.tools answered, and has no such table or build"""


def fetch(url, timeout=60, waits=(10, 30, 60)):
    """What wago.tools answers. It goes silent for a while now and then, so it's asked again after each of
    the waits (seconds); only its "no such thing" (400, 404) is an answer at once."""
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    for wait in (*waits, None):
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.read()
        except (OSError, http.client.HTTPException) as e:
            if wait is None or isinstance(e, urllib.error.HTTPError) and e.code in (400, 404):
                raise
            print("warning: %s: %s, asking again in %d s" % (url, e, wait), file=sys.stderr)
            time.sleep(wait)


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
            try:
                data = fetch(url, timeout=120)
            except urllib.error.HTTPError as e:
                if e.code not in (400, 404):
                    raise
                raise NotThere("wago.tools has no %s for build %s: %s" % (name, self.build, e))
            if data.startswith(b"{"):
                raise NotThere("wago.tools has no %s for build %s: %s" % (name, self.build, data[:200]))
            with open(path, "wb") as f:
                f.write(data)
            time.sleep(0.3)
        with open(path, encoding="utf-8") as f:
            rows = list(csv.DictReader(f))
        self._rows[key] = rows
        return rows

    def by_id(self, name, locale=None):
        return {int(r["ID"]): r for r in self.rows(name, locale)}

    def has(self, name):
        """whether wago.tools has (or the cache holds) the table for this build; an error when it doesn't
        answer, which says nothing about the table"""
        try:
            return len(self.rows(name)) > 0
        except NotThere:
            return False


def version(build):
    return tuple(int(p) for p in build.split("."))


BUILDS_URL = "https://wago.tools/api/builds"
# (wago.tools' list of builds, kept in the cache folder; younger than this, it isn't asked for again)
BUILDS_FILE = "wago-builds.json"
BUILDS_FRESH = 3600


def wago_builds(cache, fresh=BUILDS_FRESH, waits=(10, 30, 60)):
    """wago.tools' builds of every product ({ product: [{version, ...}] }), as it answers now: its copy in
    the cache folder when that's younger than fresh seconds, else asked again (and kept there). An error
    when it doesn't answer."""
    path = os.path.join(cache, BUILDS_FILE)
    if fresh and os.path.exists(path) and time.time() - os.path.getmtime(path) < fresh:
        try:
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
            if isinstance(data, dict):
                return data
        except ValueError:
            pass
    data = json.loads(fetch(BUILDS_URL, waits=waits))
    if not isinstance(data, dict):
        raise ValueError("wago.tools' builds aren't a list by product")
    os.makedirs(cache, exist_ok=True)
    with open(path + ".new", "w", encoding="utf-8", newline="\n") as f:
        json.dump(data, f)
    os.replace(path + ".new", path)
    return data


def listed_builds(cache, product=PRODUCT):
    """(the builds wago.tools lists for the product, a set; where that came from). Offline: the list it
    gave last time (in the cache folder, however old) and any build not older than BUILD of BUILD's major
    and minor version (1.60.*), which a build WoW Forever puts out is."""
    def of(data):
        return {b["version"] for b in data.get(product) or [] if isinstance(b, dict) and b.get("version")}
    try:
        return of(wago_builds(cache, waits=(10,))), "wago.tools"
    except (OSError, ValueError, http.client.HTTPException) as e:
        print("warning: wago.tools doesn't list its builds (%s): taking those not older than %s" % (e, BUILD),
              file=sys.stderr)
    builds, how = set(), "offline: builds not older than %s" % BUILD
    path = os.path.join(cache, BUILDS_FILE)
    if os.path.exists(path):
        try:
            with open(path, encoding="utf-8") as f:
                builds = of(json.load(f))
            how += ", and wago.tools' list of %s" % time.strftime("%Y-%m-%d", time.gmtime(os.path.getmtime(path)))
        except (ValueError, AttributeError):
            pass
    return builds, how


def same_line(build, base=BUILD):
    """whether a build is base's major.minor version and not older than it"""
    try:
        v = version(build)
    except ValueError:
        return False
    return len(v) == 4 and v[:2] == version(base)[:2] and v >= version(base)


def newest_build(cache):
    """WoW Forever's newest client build whose tables wago.tools has: a new patch's items, bosses and
    names come in without a change here. Never older than BUILD. When wago.tools doesn't say, it stops
    rather than guess: data from an older build lacks what the newest one brought (four bosses of The
    Barrow Deeps once). build_data.py --build names a build to go on without it."""
    try:
        builds = wago_builds(cache, fresh=0).get(PRODUCT)
        if not builds:
            raise ValueError("no builds of %s listed" % PRODUCT)
        newer = sorted({b["version"] for b in builds if b.get("version") and version(b["version"]) > version(BUILD)},
                       key=version, reverse=True)
        # (a build wago.tools has only just seen may not have its tables yet: the one before it then)
        for build in newer + [BUILD]:
            if Wago(cache, build).has("DungeonEncounter"):
                return build
        raise ValueError("no tables for any build since %s" % BUILD)
    except (OSError, ValueError, http.client.HTTPException) as e:
        raise SystemExit("error: wago.tools doesn't say which client build is the newest: %s" % e)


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

    def displays(self):
        """creature -> its CreatureDisplayInfo ID (the likeliest of its looks), as the game's cache had it"""
        out = {}
        for data in self.load("creature_details.enUS"):
            for npc, c in data.get("creatures", {}).items():
                looks = [d for d in c.get("displays") or [] if d.get("displayId")]
                if looks:
                    out[int(npc)] = max(looks, key=lambda d: d.get("probability") or 0)["displayId"]
        return out


class CRData:
    """Chain Reaction's game data (MIT): what the guild's players' Chain Reaction Companion recorded in WoW
    Forever, collected through CR Sidekick and merged by cr.danpiel.net, whose export
    (tools/fetch_sources.sh: <cache>/crdata) is laid out as EG Link's output, with EG Link's fields and
    a few of its own (seen, sources, names, recipes, items). Read with EG Link's interface (files, load).

    Only WoW Forever's data goes in: the product wowf only, and only the client builds wago.tools lists
    for it (offline: sources.listed_builds); a file whose meta names another product or build, another
    schema or licence is left out too. taken and skipped say which builds were read and which weren't,
    and why. CRData(None): none."""

    PRODUCT = PRODUCT
    SCHEMA = 1
    LICENSE = "MIT"

    def __init__(self, folder, cache=None):
        self.folder = folder
        self.dir = os.path.join(folder, "data") if folder else None
        self.taken, self.skipped = [], []       # [build], [(product/build, why)]
        self.how = None                         # where the list of WoW Forever's builds came from
        self._builds = []                       # [(version, folder)] read, oldest first
        self._left = set()                      # files left out (warned once)
        if not folder:
            return
        if not os.path.isdir(self.dir):
            print("warning: Chain Reaction's data: no data folder in %s, building without it" % folder, file=sys.stderr)
            self.dir = None
            return
        listed, self.how = listed_builds(cache or folder)
        for product in sorted(os.listdir(self.dir)):
            pdir = os.path.join(self.dir, product)
            if not os.path.isdir(pdir):
                continue
            for build in sorted(os.listdir(pdir)):
                if not os.path.isdir(os.path.join(pdir, build)):
                    continue
                if product != self.PRODUCT:
                    self.skipped.append(("%s/%s" % (product, build), "not WoW Forever's"))
                elif not re.match(r"^\d+\.\d+\.\d+\.\d+$", build):
                    self.skipped.append(("%s/%s" % (product, build), "not a client build"))
                elif build in listed or (self.how != "wago.tools" and same_line(build)):
                    self._builds.append((version(build), os.path.join(pdir, build)))
                else:
                    self.skipped.append(("%s/%s" % (product, build), "wago.tools doesn't list it for %s" % self.PRODUCT))
        self._builds.sort()
        self.taken = [".".join(map(str, v)) for v, _ in self._builds]

    def summary(self):
        """lines for the build's output: the builds read and those left out"""
        if not self.folder:
            return ["Chain Reaction's data: not read"]
        out = ["Chain Reaction's data (%s): builds read: %s" % (
            self.folder, ", ".join(self.taken) or "none")]
        if self.how and self.how != "wago.tools":
            out.append("  (WoW Forever's builds: %s)" % self.how)
        for b, why in self.skipped:
            out.append("  left out: %s (%s)" % (b, why))
        return out

    def files(self, dataset):
        """the dataset's files of the builds read, the oldest build's first"""
        return [p for _, d in self._builds for p in [os.path.join(d, dataset + ".json")] if os.path.exists(p)]

    def load(self, dataset):
        for path in self.files(dataset):
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
            meta = (data.get("meta") or {}) if isinstance(data, dict) else None
            build = os.path.basename(os.path.dirname(path))
            why = None
            if meta is None:
                why = "not a dataset"
            elif meta.get("product", self.PRODUCT) != self.PRODUCT or meta.get("clientBuild", build) != build:
                why = "its meta says %s %s" % (meta.get("product"), meta.get("clientBuild"))
            elif meta.get("schemaVersion", self.SCHEMA) != self.SCHEMA:
                why = "schema %s, not %d" % (meta.get("schemaVersion"), self.SCHEMA)
            elif meta.get("license", self.LICENSE) != self.LICENSE:
                why = "licence %s" % meta.get("license")
            if why:
                if path not in self._left:
                    self._left.add(path)
                    print("warning: Chain Reaction's data: %s left out: %s" % (path, why), file=sys.stderr)
                continue
            yield data

    def _looks(self, dataset):
        counts = collections.defaultdict(collections.Counter)
        for data in self.load(dataset):
            for i, r in (data.get(dataset) or {}).items():
                for look, n in ((r.get("displays") if isinstance(r, dict) else None) or {}).items():
                    if str(i).isdigit() and str(look).isdigit() and isinstance(n, int) and n > 0:
                        counts[int(i)][int(look)] += n
        # (the one seen most; of two seen as often, the lower ID: the same at every build)
        return {i: min(c, key=lambda look: (-c[look], look)) for i, c in counts.items()}

    def displays(self):
        """creature -> its CreatureDisplayInfo ID, the look players saw most (the addon, from 1.21.0)"""
        return self._looks("creatures")

    def boss_displays(self):
        """encounter -> the look seen most on its boss frames, for bosses the game doesn't name"""
        return self._looks("encounters")


def map_frames(cache):
    """(instance map, its floor picture's first tile file ID) -> [(minX, minY, maxX, maxY, u0, v0, u1, v1)]:
    the world yards a floor's picture covers (x north, y west) and where on it (0..1) they go"""
    w = Wago(cache, build=FRAMES_BUILD)
    first = {}
    for t in w.rows("UiMapArtTile"):
        if t["RowIndex"] == "0" and t["ColIndex"] == "0" and t["LayerIndex"] == "0":
            first[t["UiMapArtID"]] = int(t["FileDataID"])
    art = {}
    for a in w.rows("UiMapXMapArt"):
        if a["UiMapArtID"] in first:
            art.setdefault(int(a["UiMapID"]), first[a["UiMapArtID"]])
    out = collections.defaultdict(list)
    for r in w.rows("UiMapAssignment"):
        ui = [float(r[k]) for k in ("UiMin_0", "UiMin_1", "UiMax_0", "UiMax_1")]
        reg = [float(r["Region_%d" % i]) for i in (0, 1, 3, 4)]
        um = int(r["UiMapID"])
        # (a row that frames a whole continent round the dungeon, or reaches past the picture, isn't
        # its floor's)
        if um not in art or min(ui) < 0 or max(ui) > 1 or ui[2] <= ui[0] or ui[3] <= ui[1] \
                or reg[2] <= reg[0] or reg[3] <= reg[1] or reg[2] - reg[0] >= 10000:
            continue
        frame = tuple(reg + ui)
        key = (int(r["MapID"]), art[um])
        if frame not in out[key]:
            out[key].append(frame)
    return out


def on_frame(frame, x, y):
    """world yards -> (x, y) 0..1 across the floor's picture, or None off it"""
    min_x, min_y, max_x, max_y, u0, v0, u1, v1 = frame
    if not (min_x <= x <= max_x and min_y <= y <= max_y):
        return None
    return u0 + (u1 - u0) * (max_y - y) / (max_y - min_y), v0 + (v1 - v0) * (max_x - x) / (max_x - min_x)


class GameCaches:
    """What EG Link's players' game caches and sessions say of the creatures and objects: their names and
    the creatures' ranks (0 normal, 1 elite, 2 rare elite, 3 boss, 4 rare) as the caches had them
    (creature_details, object_details; a later build's over an earlier one's), the sides of those they
    talked to, and where players saw them (npcs: those they talked to, creatures: those they fought or
    saw). Chain Reaction's data (cr, a CRData) only fills in what EG Link has nothing of: the name and
    rank of a creature or object, the side of a creature, the places of one EG Link never placed."""

    # (UnitClassification, as Chain Reaction's addon counts it -> the caches' rank)
    RANKS = {"normal": 0, "elite": 1, "rareelite": 2, "worldboss": 3, "rare": 4}

    def __init__(self, eg, cr=None):
        self.eg = eg
        self.cr = cr or CRData(None)
        # (how many of each Chain Reaction's data filled in: names, sides, places)
        self.cr_named = self.cr_sides = self.cr_placed = 0

    def table(self, name):
        """[{id, name, rank}] of the creatures (name "npc") or [{id, name}] of the objects ("object")"""
        if name not in ("npc", "object"):
            return []
        dataset, key = ("creature_details.enUS", "creatures") if name == "npc" else ("object_details.enUS", "objects")
        rows = {}
        for data in self.eg.load(dataset):
            for i, c in data.get(key, {}).items():
                if c.get("name"):
                    rows[int(i)] = {"id": int(i), "name": c["name"]}
                    if name == "npc":
                        rows[int(i)]["rank"] = c.get("classification") or 0
        # (Chain Reaction's players' English names, a later build's over an earlier one's, and the rank
        # they saw most often: only for those the caches don't name)
        cr = {}
        sets = ((("creatures", "creatures"), ("npcs", "npcs"), ("vendors", "vendors"), ("trainers", "trainers"))
                if name == "npc" else (("npcs", "objects"),))
        for dataset, key in reversed(sets):
            for data in self.cr.load(dataset):
                for i, c in (data.get(key) or {}).items():
                    if str(i).isdigit() and isinstance(c, dict) and isinstance(c.get("name"), str) and c["name"].strip() \
                            and int(i) not in rows:
                        r = cr.setdefault(int(i), {"id": int(i)})
                        r["name"] = c["name"].strip()
                        ranks = collections.Counter()
                        # (classifications only lists the ranks seen; how often is in classificationCounts)
                        for k, n in (c.get("classificationCounts") or {}).items():
                            if k in self.RANKS and isinstance(n, int):
                                ranks[self.RANKS[k]] += n
                        if name == "npc" and (ranks or "rank" not in r):
                            r["rank"] = max(sorted(ranks), key=lambda k: ranks[k]) if ranks else 0
        self.cr_named += len(cr)
        rows.update(cr)
        return [rows[i] for i in sorted(rows)]

    SIDES = {"Alliance": 1, "Horde": 2}

    def sides(self):
        """creature -> its side (1 Alliance, 2 Horde; 0 neither: friendly to both) as players who talked to it
        saw it (npcs), a later build's over an earlier one's; a record without a side doesn't take away one an
        earlier build gave. Chain Reaction's data: the creatures EG Link's players never talked to."""
        out = {}
        for data in self.eg.load("npcs"):
            for i, c in data.get("npcs", {}).items():
                if c.get("side") in self.SIDES:
                    out[int(i)] = self.SIDES[c["side"]]
                else:
                    out.setdefault(int(i), 0)
        cr = {}
        for data in self.cr.load("npcs"):
            for i, c in (data.get("npcs") or {}).items():
                if not str(i).isdigit() or not isinstance(c, dict) or int(i) in out:
                    continue
                if c.get("side") in self.SIDES:
                    cr[int(i)] = self.SIDES[c["side"]]
                else:
                    cr.setdefault(int(i), 0)
        self.cr_sides = sum(1 for s in cr.values() if s)
        out.update(cr)
        return out

    def places(self):
        """("npc" | "object", ID) -> [(instance map, uiMap, x, y)]: where players saw it (x, y 0..1 on that
        uiMap; uiMap None where the game gave none, inside an instance), every build's; Chain Reaction's
        players' for those EG Link's never placed"""
        out = collections.defaultdict(list)
        for source in (self.eg, self.cr):
            cr = collections.defaultdict(list) if source is self.cr else out
            for dataset, keys in (("npcs", (("npc", "npcs"), ("object", "objects"))), ("creatures", (("npc", "creatures"),))):
                for data in source.load(dataset):
                    for kind, key in keys:
                        for i, c in (data.get(key) or {}).items():
                            if source is self.cr and (not str(i).isdigit() or not isinstance(c, dict) or (kind, int(i)) in out):
                                continue
                            for p in c.get("positions") or []:
                                if not isinstance(p, dict) or p.get("instance") is None:
                                    continue
                                cr[(kind, int(i))].append((p["instance"], p.get("uiMap"), p.get("mapX"), p.get("mapY")))
            if source is self.cr:
                self.cr_placed = len(cr)
                out.update(cr)
        return out


# (where OpenMap keeps its textures for WoW Forever: its own dungeons' maps are there)
OPENMAP_TEXTURES = "Interface\\AddOns\\OpenMap\\Media\\Textures\\Forever\\"


class OpenMapData:
    """OpenMap's Data/Forever: Blizzard's map tiles per dungeon floor, and where bosses are on them."""

    def __init__(self, folder):
        self.dir = folder

    def _text(self, name):
        with open(os.path.join(self.dir, name), encoding="utf-8") as f:
            return f.read()

    def dungeon_maps(self):
        """map -> its floors: Blizzard's maps (tiles: file IDs), else for WoW Forever's own dungeons the
        ones OpenMap ships, drawn by players or built from the minimap's pictures (tiles: paths to
        OpenMap's textures, openmap set; credit: who drew it), in the order OpenMap shows them"""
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
        for file, folder in (("DungeonDrawn.lua", "MapDungeonDrawn"), ("DungeonMinimap.lua", "MapDungeonMinimap")):
            for mid, floors in self._own_maps(file, folder).items():
                out.setdefault(mid, floors)
        return out

    def _own_maps(self, file, folder):
        path = os.path.join(self.dir, file)
        if not os.path.exists(path):
            return {}
        text = self._text(file)
        out = {}
        for m in re.finditer(r"^\t\[(\d+)\] = \{[^\n]*\n(.*?)^\t\},", text, re.S | re.M):
            floors = []
            for f in re.finditer(r"^\t\t\{(.*)\},?$", m.group(2), re.M):
                tiles = re.findall(r'P \.\. "([^"]+)"', f.group(1))
                if len(tiles) != 12:
                    continue
                name = re.search(r'\bname = "((?:[^"\\]|\\.)*)"', f.group(1))
                credit = re.search(r'\bcredit = "((?:[^"\\]|\\.)*)"', f.group(1))
                floors.append({"tiles": [OPENMAP_TEXTURES + folder + "\\" + t for t in tiles], "name": name and name.group(1),
                               "wing": None, "credit": credit and credit.group(1), "openmap": True})
            if floors:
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


class QuestieTraces:
    """QuestieDB's machine-made trace corrections for WoW Forever's items (foreverItemTraces.lua): the
    creatures and objects Questie's players saw each item drop from, no counts. QuestieDB has no
    licence and its maintainers ask it be treated as all rights reserved: only these facts are read
    (which creature dropped which item), never its files or text, and the data says where they
    came from; tools/build_data.py --no-questie builds without them."""

    ENTRY = re.compile(r"^ *\[(\d+)\] = \{\n(.*?)^ *\},?$", re.S | re.M)
    DROPS = re.compile(r"\[itemKeys\.(npcDrops|objectDrops)(?:_add)?\] = \{([\d,\s]*)\}")

    def __init__(self, folder):
        self.npc = collections.defaultdict(set)     # creature -> items
        self.obj = collections.defaultdict(set)     # object -> items
        self.items = 0
        if folder is None:
            return
        path = os.path.join(folder, "foreverItemTraces.lua")
        if not os.path.exists(path):
            print("warning: no %s, building without Questie's traces" % path, file=sys.stderr)
            return
        with open(path, encoding="utf-8") as f:
            text = f.read()
        for m in self.ENTRY.finditer(text):
            iid = int(m.group(1))
            for kind, ids in self.DROPS.findall(m.group(2)):
                for x in re.findall(r"\d+", ids):
                    (self.npc if kind == "npcDrops" else self.obj)[int(x)].add(iid)
            self.items += 1


class LuaName(str):
    """a name in a Lua file's data (ALLIANCE_ONLY, MAP.ELWYNN_FOREST, true)"""


class LuaTable:
    """a Lua table: its keyed values (keys) and its list (items)"""
    __slots__ = ("keys", "items")

    def __init__(self):
        self.keys, self.items = {}, []


class LuaCall:
    """a call in a Lua file's data: fn(args), and name, the comment on the line it starts on"""
    __slots__ = ("fn", "args", "name")

    def __init__(self, fn):
        self.fn, self.args, self.name = fn, [], None


class LuaData:
    """The data in a Lua file such as AllTheThings' database: the calls at its top level (calls), each one's
    arguments read into numbers, strings, names (LuaName), tables (LuaTable) and calls (LuaCall). Not a Lua
    parser: what isn't data (operators, functions' bodies) is skipped."""

    TOKEN = re.compile(r"""--\[(=*)\[.*?\]\1\]|--[^\n]*|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|\[(=*)\[.*?\]\2\]"""
                       r"""|[A-Za-z_][A-Za-z0-9_.]*|\d+(?:\.\d+)?|[(){}=,;\n-]""", re.S)
    OPENS = {"function", "if", "do", "repeat"}

    def __init__(self, text):
        self.toks = [m.group(0) for m in self.TOKEN.finditer(text)]
        self.pos = 0
        self.calls = []
        n = len(self.toks)
        while self.pos < n:
            t = self.toks[self.pos]
            if t == "function":
                self.function()
            elif self.ident(t) and self.peek(1) == "(":
                self.pos += 1
                self.calls.append(self.call(t))
            else:
                self.pos += 1

    @staticmethod
    def ident(t):
        return t[:1].isalpha() or t[:1] == "_"

    def skip(self):
        while self.pos < len(self.toks) and (self.toks[self.pos] == "\n" or self.toks[self.pos].startswith("--")):
            self.pos += 1

    def peek(self, k):
        """the k-th token after this one that's not a line's end or a comment"""
        p = self.pos
        while k:
            p += 1
            while p < len(self.toks) and (self.toks[p] == "\n" or self.toks[p].startswith("--")):
                p += 1
            k -= 1
        return self.toks[p] if p < len(self.toks) else None

    def function(self):
        depth = 0
        while self.pos < len(self.toks):
            t = self.toks[self.pos]
            self.pos += 1
            if t in self.OPENS:
                depth += 1
            elif t in ("end", "until"):
                depth -= 1
                if depth <= 0:
                    return

    def value(self):
        self.skip()
        if self.pos >= len(self.toks):
            return None
        t = self.toks[self.pos]
        if t == "{":
            return self.table()
        if t == "-":
            self.pos += 1
            v = self.value()
            return -v if isinstance(v, (int, float)) else v
        if t[0].isdigit():
            self.pos += 1
            return float(t) if "." in t else int(t)
        if t[0] in "\"'":
            self.pos += 1
            return t[1:-1]
        if t == "function":
            self.function()
            return None
        if self.ident(t):
            self.pos += 1
            self.skip()
            if self.pos < len(self.toks) and self.toks[self.pos] == "(":
                return self.call(t)
            return LuaName(t)
        if t == "(":
            self.rest(")")
            self.pos += 1
            return None
        if t.startswith("["):
            self.pos += 1
            return t
        return None

    def rest(self, close):
        """skip what's left of a value: up to the next , or ; or close at this depth"""
        depth = 0
        while self.pos < len(self.toks):
            t = self.toks[self.pos]
            if t in "({":
                depth += 1
            elif t in ")}":
                if depth == 0:
                    return
                depth -= 1
            elif t in (",", ";") and depth == 0:
                return
            elif t == "function":
                self.function()
                continue
            self.pos += 1

    def table(self):
        out = LuaTable()
        self.pos += 1
        while True:
            self.skip()
            if self.pos >= len(self.toks):
                return out
            t = self.toks[self.pos]
            if t == "}":
                self.pos += 1
                return out
            if t in (",", ";"):
                self.pos += 1
                continue
            if self.ident(t) and self.peek(1) == "=" and self.peek(2) != "=":
                self.pos += 1
                self.skip()
                self.pos += 1
                out.keys[t] = self.value()
            else:
                out.items.append(self.value())
            self.rest("}")

    def call(self, fn):
        out = LuaCall(fn)
        open_at = self.pos
        self.pos += 1
        while True:
            self.skip()
            if self.pos >= len(self.toks):
                break
            t = self.toks[self.pos]
            if t == ")":
                self.pos += 1
                break
            if t == ",":
                self.pos += 1
                continue
            out.args.append(self.value())
            self.rest(")")
        # (its name: the comment on the line it starts on, after it)
        p = open_at
        while p < len(self.toks) and self.toks[p] != "\n":
            if self.toks[p].startswith("--") and not self.toks[p].startswith("--["):
                out.name = self.toks[p][2:].strip() or None
                break
            p += 1
        return out

    @staticmethod
    def items(v):
        return v.items if isinstance(v, LuaTable) else []

    @staticmethod
    def each(nodes):
        """every call in these, and in their arguments, depth first"""
        stack = list(reversed(nodes))
        while stack:
            v = stack.pop()
            if isinstance(v, LuaCall):
                yield v
                stack += reversed(v.args)
            elif isinstance(v, LuaTable):
                stack += reversed(v.items)
                stack += reversed(list(v.keys.values()))


class AtlasLoot:
    """AtlasLoot Forever's dungeon and raid loot (AtlasLoot Classic for WoW: Forever by Sliccer, GPL-2.0),
    the facts tools/read_atlasloot.py took from it into tools/atlasloot.json: instances, [{key, name,
    instance (the map's ID where AtlasLoot gives it), forever (WoW Forever's own or reworked instance),
    bosses: [{name, npcs, items, trash}]}], and source (where and which version it came from). None, or
    a file that isn't there: none."""

    def __init__(self, path):
        data = {}
        if path and os.path.exists(path):
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
        self.instances = data.get("instances", [])
        self.source = data.get("source", {})


class ATT:
    """AllTheThings' database for WoW Forever (.contrib/.db/forever, MIT), its dungeons and raids: the
    items listed under each boss, an encounter (e(<encounter>)) or a creature (n(<creature>)), and the
    creatures it names for them. Only the items right under a boss count: those under a quest, an item
    (a token's rewards), an object or a vendor don't drop from it, nor those it says come from something
    else (provider) or are bought (cost)."""

    # (a header whose creatures aren't bosses, or whose items aren't a boss's own)
    NOT_BOSSES = {"QUESTS", "VENDORS", "FACTIONS", "ACHIEVEMENTS", "REWARDS", "PROFESSIONS", "TREASURES",
                  "SPECIAL", "ZONE_DROPS", "COMMON_BOSS_DROPS"}
    # (a header whose creatures have loot of their own but aren't the instance's bosses)
    NOT_TOP = {"RARES"}
    # (calls that only wrap what's in them: a class's or a difficulty's part of a boss's loot)
    WRAPPERS = {"cl", "d", "r", "header", "createHeader", "filter", "bubbleDown", "bubbleDownClassicRep", "merge"}
    ROOTS = {"instanceroot", "inst", "root"}
    # (a part of an instance: a map of it, Dire Maul's wings)
    PARTS = {"m", "DIREMAUL_SUBMAP"}
    TOKEN = re.compile(r"""--\[(=*)\[.*?\]\1\]|--[^\n]*|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|\[(=*)\[.*?\]\2\]"""
                       r"""|[A-Za-z_][A-Za-z0-9_.]*|\d+(?:\.\d+)?|[(){}=,;\n-]""", re.S)
    IDENT = re.compile(r"^[A-Za-z_]")
    # (the game's class bits, as cl(<class>) names them; the sides races = names)
    CLASSES = {"WARRIOR": 1, "PALADIN": 2, "HUNTER": 4, "ROGUE": 8, "PRIEST": 16, "SHAMAN": 64, "MAGE": 128,
               "WARLOCK": 256, "DRUID": 1024}
    SIDES = {"ALLIANCE_ONLY": 1, "HORDE_ONLY": 2}

    def __init__(self, folder):
        self.root = os.path.join(folder, ".contrib", ".db", "forever")
        self.dir = os.path.join(self.root, "dungeons & raids")

    @staticmethod
    def words(name):
        """a file's or an instance's name as words, lower case ("zul'gurub" -> "zul gurub")"""
        return re.sub(r"[^a-z0-9]+", " ", name.lower()).strip()

    def things(self, skip=()):
        """Where each item is in AllTheThings' WoW Forever database, in the folders the cache holds
        (tools/fetch_sources.sh: the dungeons and raids, PvP) but the files skip names (their words):
        item -> [{file (under .db/forever), quests (the quests it's a reward of, through a token too),
        vendor (who sells it), side (1 Alliance, 2 Horde: races), classes (the cl() it's under: bits),
        cost ([(kind "c" currency or "i" item, id, amount)] it's bought for), given (it's given up for
        something: a quest's or a vendor's cost)}], and file -> [(vendor, side)]: every vendor a file
        lists, those whose wares are another's (sym) too."""
        items, vendors = collections.defaultdict(list), collections.defaultdict(list)
        for path in sorted(glob.glob(os.path.join(self.root, "**", "*.lua"), recursive=True)):
            if self.words(os.path.basename(path)[:-4]) in skip:
                continue
            with open(path, encoding="utf-8") as f:
                self._things(f.read(), os.path.relpath(path, self.root).replace(os.sep, "/"), items, vendors)
        return items, vendors

    def _things(self, text, file, items, vendors):
        stack = []          # frames: {"t": "(" or "{", "fn", "arg", "key", "vals", "quests", "side", "rec", "cost"}
        pending = None      # the key whose value comes next ("races = ...")
        callkey = None      # the key of the call whose name was just read ("allianceQuestData = q(")
        last = None
        toks = [m.group(0) for m in self.TOKEN.finditer(text)]
        toks = [t for t in toks if t != "\n" and not t.startswith("--")]

        def up(test):
            return next((f for f in reversed(stack) if test(f)), None)

        def number(tok):
            return tok is not None and tok.isdigit()

        def context():
            # (the quest an item is a reward of: the nearest q(), or the quests a table holds as its
            # allianceQuestData and hordeQuestData; a vendor: the nearest n(<creature>) under VENDORS)
            q = up(lambda f: (f["t"] == "(" and f["fn"] == "q" and number(f["arg"])) or f.get("quests"))
            quests = ([int(q["arg"])] if q["t"] == "(" else list(q["quests"])) if q else []
            npc = up(lambda f: f["t"] == "(" and f["fn"] == "n" and number(f["arg"]))
            outer = stack[:next(k for k, f in enumerate(stack) if f is npc)] if npc else []
            under = any(f["t"] == "(" and f["fn"] == "n" and f["arg"] == "VENDORS" for f in outer)
            side = up(lambda f: f.get("side"))
            cl = up(lambda f: f["t"] == "(" and f["fn"] == "cl" and f["arg"] in self.CLASSES)
            return {"file": file, "quests": quests, "vendor": int(npc["arg"]) if under else None,
                    "side": side["side"] if side else None, "classes": self.CLASSES[cl["arg"]] if cl else 0}

        for n, tok in enumerate(toks):
            nxt = toks[n + 1] if n + 1 < len(toks) else None
            key = None
            if pending is not None and tok != "=":
                key, pending = pending, None
            if tok == "=":
                if last and self.IDENT.match(last):
                    pending = last
            elif tok == "(":
                fn = last if last and self.IDENT.match(last) else None
                frame = {"t": "(", "fn": fn, "arg": nxt, "key": callkey}
                if fn == "i" and number(nxt):
                    frame["rec"] = context()
                    items[int(nxt)].append(frame["rec"])
                stack.append(frame)
            elif tok == "{":
                stack.append({"t": "{", "key": key, "vals": []})
            elif tok in (")", "}"):
                if not stack:
                    continue
                frame = stack.pop()
                parent = stack[-1] if stack else None
                if frame["t"] == "{":
                    if parent and parent["t"] == "{" and parent.get("key") == "cost" and len(frame["vals"]) >= 2:
                        # ({ "i", 274895, 10 }: a part of what something costs)
                        kind, cid = frame["vals"][0].strip("\"'"), frame["vals"][1]
                        amount = frame["vals"][2] if len(frame["vals"]) > 2 else "1"
                        if kind in ("c", "i") and number(cid) and number(amount):
                            parent.setdefault("cost", []).append((kind, int(cid), int(amount)))
                            if kind == "i":
                                items[int(cid)].append(dict(context(), given=True, quests=[], vendor=None))
                    elif frame.get("key") == "cost" and frame.get("cost"):
                        call = up(lambda f: f["t"] == "(")
                        if call is not None and call.get("rec") is not None and len(stack) >= 2 and stack[-2] is call:
                            call["rec"]["cost"] = frame["cost"]
                    if parent and parent["t"] == "(" and frame.get("side"):
                        parent["side_own"] = frame["side"]
                else:
                    if frame["fn"] == "q" and number(frame["arg"]) and frame["key"] in ("allianceQuestData", "hordeQuestData") \
                            and parent and parent["t"] == "{":
                        parent.setdefault("quests", []).append(int(frame["arg"]))
                    if frame["fn"] == "n" and number(frame["arg"]) \
                            and any(f["t"] == "(" and f["fn"] == "n" and f["arg"] == "VENDORS" for f in stack):
                        side = frame.get("side_own") or (up(lambda f: f.get("side")) or {}).get("side")
                        vendors[file].append((int(frame["arg"]), side))
            else:
                if key == "races" and tok in self.SIDES:
                    table = up(lambda f: f["t"] == "{")
                    if table is not None:
                        table["side"] = self.SIDES[tok]
                if stack and stack[-1]["t"] == "{" and tok not in (",", ";", "-"):
                    stack[-1]["vals"].append(tok)
            callkey = key if self.IDENT.match(tok) and nxt == "(" else None
            last = tok

    # (the races a quest is for, as races = names them: the side they're on)
    RACES = {"HUMAN": 1, "DWARF": 1, "NIGHTELF": 1, "GNOME": 1, "SKYBORNE_ALLIANCE": 1, "ALLIANCE_PALADINS": 1,
             "ALLIANCE_SHAMANS": 1, "ORC": 2, "UNDEAD": 2, "TAUREN": 2, "TROLL": 2, "SKYBORNE_HORDE": 2,
             "HORDE_PALADINS": 2, "HORDE_SHAMANS": 2}

    def quests(self, skip=()):
        """Every quest AllTheThings' WoW Forever database lists, in the folders the cache holds (the zones,
        the dungeons and raids, PvP, the holidays and world events) but the files skip names (their
        words), those it says the game removed left out: quest -> {name (its comment: the English title),
        files, givers [creature] (qg, qgs, a creature that provides it), starts [("o"|"i", id)] (provider: an object or an item that starts it or that
        it needs), pre
        [quest] (sourceQuest(s)), any (only one of pre is needed: sourceQuestNumRequired = 1), breadcrumb,
        alt [quest] (altQuests: those that shut it), side (1 Alliance, 2 Horde), classes (bits), lvl (the
        level to take it), repeatable, rewards [item] (the i() right under it), objectives [("i"|"o"|"k",
        id)] (objective(): what it asks for, the creatures that carry it), carriers {item: [creature]} (the
        creatures an objective's item comes from), coord (uiMap, x, y) (where its
        giver is, x and y 0..1; None where its map isn't known), max_rep (faction, standing) (maxReputation:
        the standing with that faction past which it gives none; each a number or the name AllTheThings
        gives it, FACTION_TIMBERMAW_HOLD, EXALTED; None)}"""
        self.uimaps = self.maps()
        out = {}
        for path in sorted(glob.glob(os.path.join(self.root, "**", "*.lua"), recursive=True)):
            if self.words(os.path.basename(path)[:-4]) in skip:
                continue
            with open(path, encoding="utf-8") as f:
                text = f.read()
            tree = LuaData(text).calls
            # (the file's own numbers: local FESTIVAL_FLAMEKEEPER_ID = 16788;)
            consts = {k: int(v) for k, v in re.findall(r"^local ([A-Z][A-Z0-9_]*) = (\d+);", text, re.M)}
            file = os.path.relpath(path, self.root).replace(os.sep, "/")
            for call in self._quest_calls(tree):
                self._quest(call, file, out, consts)
        return out

    # (a table that lists a quest's two sides' copies: what's around them is both's)
    PAIR = {"allianceQuestData": "ALLIANCE_ONLY", "hordeQuestData": "HORDE_ONLY"}

    def _quest_calls(self, tree):
        """every q(<quest>) in the tree, depth first; those of a pair of a side's copies ({allianceQuestData
        = q(), hordeQuestData = q(), qg = ...}) with the table's keys (who gives them, where, the quests
        before them) under their own, and their side"""
        stack = list(reversed(tree))
        while stack:
            v = stack.pop()
            if isinstance(v, LuaCall):
                # (the quests the game completes behind the scenes, with another: not ones to take)
                if v.fn == "root" and v.args and v.args[0] == "ROOTS.HiddenQuestTriggers":
                    continue
                if v.fn == "q" and v.args and isinstance(v.args[0], int):
                    yield v
                stack += reversed(v.args)
            elif isinstance(v, LuaTable):
                pair = {k: c for k, c in v.keys.items() if k in self.PAIR and isinstance(c, LuaCall)
                        and c.fn == "q" and c.args and isinstance(c.args[0], int)}
                for k, c in pair.items():
                    own = c.args[1] if len(c.args) > 1 and isinstance(c.args[1], LuaTable) else LuaTable()
                    t = LuaTable()
                    t.keys = {x: y for x, y in v.keys.items() if x not in pair}
                    t.keys.update(own.keys)
                    t.keys.setdefault("races", LuaName(self.PAIR[k]))
                    t.items = own.items
                    both = LuaCall("q")
                    both.args, both.name = [c.args[0], t], c.name
                    yield both
                    stack += reversed(c.args[1:])
                stack += reversed(v.items)
                stack += reversed([y for x, y in v.keys.items() if x not in pair])

    def places(self):
        """("npc" | "object", ID) -> [(uiMap, x, y)]: where AllTheThings' WoW Forever database puts the
        creatures (n()) and objects (o()) it lists with coordinates (coord, coords; x and y 0..1), every
        folder the cache holds"""
        uimaps = self.maps()
        out = collections.defaultdict(list)
        for path in sorted(glob.glob(os.path.join(self.root, "**", "*.lua"), recursive=True)):
            with open(path, encoding="utf-8") as f:
                tree = LuaData(f.read()).calls
            for call in LuaData.each(tree):
                if call.fn not in ("n", "o") or len(call.args) < 2 or not isinstance(call.args[0], int) \
                        or not isinstance(call.args[1], LuaTable):
                    continue
                k = call.args[1].keys
                for c in [k["coord"]] if isinstance(k.get("coord"), LuaTable) else LuaData.items(k.get("coords")):
                    v = c.items if isinstance(c, LuaTable) else []
                    if len(v) >= 3 and all(isinstance(x, (int, float)) for x in v[:2]) and uimaps.get(v[2]):
                        out[("npc" if call.fn == "n" else "object", call.args[0])].append(
                            (uimaps[v[2]], round(v[0] / 100.0, 4), round(v[1] / 100.0, 4)))
        return out

    def common_drops(self):
        """[(file, item, creatures)]: what the dungeons' and raids' files say several bosses drop
        (n(COMMON_BOSS_DROPS): Dire Maul's guards' loot, Scholomance's crypt's), the creatures (its crs, or
        the item's own) that do; creatures None: any boss of the file's instance (Dire Maul's books)"""
        out = []
        for path in sorted(glob.glob(os.path.join(self.dir, "*.lua"))):
            with open(path, encoding="utf-8") as f:
                tree = LuaData(f.read()).calls
            file = os.path.basename(path)
            for call in LuaData.each(tree):
                if call.fn != "n" or not call.args or call.args[0] != "COMMON_BOSS_DROPS" \
                        or len(call.args) < 2 or not isinstance(call.args[1], LuaTable):
                    continue
                t = call.args[1]
                crs = self._ints(t.keys.get("crs")) or None
                stack = list(t.items) + LuaData.items(t.keys.get("groups"))
                while stack:
                    g = stack.pop(0)
                    if not isinstance(g, LuaCall):
                        continue
                    if g.fn == "i" and g.args and isinstance(g.args[0], int):
                        gk = g.args[1].keys if len(g.args) > 1 and isinstance(g.args[1], LuaTable) else {}
                        out.append((file, g.args[0], self._ints(gk.get("crs")) or crs))
                    elif g.fn in self.WRAPPERS:
                        stack += [a for a in g.args if isinstance(a, LuaCall)] + \
                            [x for a in g.args if isinstance(a, LuaTable) for x in a.items + LuaData.items(a.keys.get("groups"))]
        return out

    @staticmethod
    def _ints(v):
        return [x for x in ([v] if isinstance(v, int) else LuaData.items(v)) if isinstance(x, int)]

    def world_drops(self):
        """the items AllTheThings' world drops list (any creature of a level range may drop them), not those
        it says only some creatures drop (cr, crs: the recipes a set of dungeon bosses share) or come from
        something else (provider)"""
        out = set()
        for path in sorted(glob.glob(os.path.join(self.root, "world drops", "*.lua"))):
            with open(path, encoding="utf-8") as f:
                tree = LuaData(f.read()).calls
            stack = [(c, False) for c in tree]
            while stack:
                v, some = stack.pop()
                if isinstance(v, LuaCall):
                    t = next((a for a in v.args if isinstance(a, LuaTable)), None)
                    some = some or bool(t and any(k in t.keys for k in ("cr", "crs", "provider", "providers")))
                    if v.fn == "i" and v.args and isinstance(v.args[0], int) and not some:
                        out.add(v.args[0])
                    stack += [(a, some) for a in v.args]
                elif isinstance(v, LuaTable):
                    stack += [(x, some) for x in v.items + list(v.keys.values())]
        return out

    def maps(self):
        """the map names AllTheThings' coordinates use (MAP.ELWYNN_FOREST) -> uiMap"""
        path = os.path.join(self.root, ".config", "constants", "maps.lua")
        if not os.path.exists(path):
            return {}
        with open(path, encoding="utf-8") as f:
            return {"MAP." + k: int(v) for k, v in re.findall(r"^\s*([A-Z0-9_]+)\s*=\s*(\d+)\s*;", f.read(), re.M)}

    def _quest(self, call, file, out, consts=None):
        t = call.args[1] if len(call.args) > 1 and isinstance(call.args[1], LuaTable) else LuaTable()
        k = t.keys
        if any(isinstance(x, LuaName) and "REMOVED" in x for x in LuaData.items(k.get("timeline"))):
            return
        q = out.setdefault(call.args[0], {"name": None, "files": [], "givers": [], "starts": [], "pre": [],
                                          "any": False, "breadcrumb": False, "alt": [], "side": 0, "classes": 0,
                                          "lvl": 0, "repeatable": False, "rewards": [], "objectives": [],
                                          "carriers": {}, "coord": None, "max_rep": None})
        q["name"] = q["name"] or call.name
        if file not in q["files"]:
            q["files"].append(file)

        def ints(v):
            vs = [v] if isinstance(v, (int, LuaName)) else LuaData.items(v)
            return [x for x in ((consts or {}).get(x, x) if isinstance(x, LuaName) else x for x in vs) if isinstance(x, int)]

        def add(lst, values):
            lst += [v for v in values if v not in lst]
        provs = [k["provider"]] if isinstance(k.get("provider"), LuaTable) else LuaData.items(k.get("providers"))
        add(q["givers"], ints(k.get("qg")) + ints(k.get("qgs")) + [
            p.items[1] for p in provs if isinstance(p, LuaTable) and len(p.items) >= 2 and p.items[0] == "n"
            and isinstance(p.items[1], int)])
        # (one quest that each side takes from its own: allianceQuestData = { qg = ... })
        for side in self.PAIR:
            if isinstance(k.get(side), LuaTable):
                add(q["givers"], ints(k[side].keys.get("qg")) + ints(k[side].keys.get("qgs")))
        add(q["starts"], [(p.items[0], p.items[1]) for p in provs if isinstance(p, LuaTable) and len(p.items) >= 2
                          and p.items[0] in ("o", "i") and isinstance(p.items[1], int)])
        add(q["pre"], ints(k.get("sourceQuest")) + ints(k.get("sourceQuests")))
        q["any"] = q["any"] or (k.get("sourceQuestNumRequired") == 1 and len(q["pre"]) > 1)
        q["breadcrumb"] = q["breadcrumb"] or k.get("isBreadcrumb") == "true"
        add(q["alt"], ints(k.get("altQuests")))
        races = k.get("races")
        sides = {self.RACES.get(r) for r in ([races] if isinstance(races, LuaName) else LuaData.items(races))
                 if isinstance(r, str)} | ({self.SIDES[races]} if races in self.SIDES else set())
        sides.discard(None)
        if len(sides) == 1 and not q["side"]:
            q["side"] = sides.pop()
        for c in LuaData.items(k.get("classes")):
            q["classes"] |= self.CLASSES.get(c, 0)
        lvl = k.get("lvl")
        lvl = lvl if isinstance(lvl, int) else next(iter(ints(lvl)), 0)
        q["lvl"] = q["lvl"] or lvl
        coords = [k["coord"]] if isinstance(k.get("coord"), LuaTable) else LuaData.items(k.get("coords"))
        for c in coords:
            v = c.items if isinstance(c, LuaTable) else []
            if not q["coord"] and len(v) >= 3 and all(isinstance(x, (int, float)) for x in v[:2]) \
                    and getattr(self, "uimaps", {}).get(v[2]):
                q["coord"] = (self.uimaps[v[2]], round(v[0] / 100.0, 4), round(v[1] / 100.0, 4))
        q["repeatable"] = q["repeatable"] or any(k.get(x) == "true" for x in ("repeatable", "isDaily", "isWeekly", "isMonthly"))
        cap = k.get("maxReputation")
        if isinstance(cap, LuaTable) and len(cap.items) >= 2 and not q["max_rep"]:
            q["max_rep"] = tuple(cap.items[:2])
        # (its groups: the items it rewards, its objectives; a class's or a difficulty's part unwrapped)
        stack = list(LuaData.items(k.get("groups")))
        while stack:
            g = stack.pop(0)
            if not isinstance(g, LuaCall):
                continue
            if g.fn == "i" and g.args and isinstance(g.args[0], int):
                gk = g.args[1].keys if len(g.args) > 1 and isinstance(g.args[1], LuaTable) else {}
                if "provider" not in gk and "providers" not in gk and "cost" not in gk:
                    add(q["rewards"], [g.args[0]])
            elif g.fn == "objective" and len(g.args) > 1 and isinstance(g.args[1], LuaTable):
                ok = g.args[1].keys
                provs = [ok["provider"]] if isinstance(ok.get("provider"), LuaTable) else LuaData.items(ok.get("providers"))
                crs = ints(ok.get("cr")) + ints(ok.get("crs"))
                for p in provs:
                    if isinstance(p, LuaTable) and len(p.items) >= 2 and p.items[0] in ("i", "o") and isinstance(p.items[1], int):
                        add(q["objectives"], [(p.items[0], p.items[1])])
                        if p.items[0] == "i" and crs:
                            add(q["carriers"].setdefault(p.items[1], []), crs)
                add(q["objectives"], [("k", n) for n in crs])
            elif g.fn in self.WRAPPERS:
                stack += [a for a in g.args if isinstance(a, LuaCall)] + \
                    [x for a in g.args if isinstance(a, LuaTable) for x in a.items]

    HYJAL_HEADERS = {"TIME_LOST_BATTALION": "3339", "SYLVESTRIS_AND_STORMWRAITH": "3340",
                     "COUNCIL_OF_THORNS": "3347"}

    def bosses(self):
        """[{file, root, enc (None for a creature's), npcs, name, items, top}] in each file's order; root: the
        ID its instance is listed under (the game's map for WoW Forever's own instances, the encounter
        journal's instance for the classic ones); top: a boss of the instance itself (not a rare, a vendor or
        a quest's creature)"""
        return [b for b in self._all() if not b["chest"]]

    def chests(self):
        """object -> {name, items}: the chests the dungeons' and raids' files list (o(<object>)) and what's
        in them"""
        out = {}
        for b in self._all():
            for o in b["objects"]:
                c = out.setdefault(o, {"name": b["name"], "items": []})
                c["items"] += [i for i in b["items"] if i not in c["items"]]
        return out

    def _all(self):
        if not hasattr(self, "_bosses"):
            self._bosses = []
            for path in sorted(glob.glob(os.path.join(self.dir, "*.lua"))):
                with open(path, encoding="utf-8") as f:
                    self._bosses += self._read(f.read(), os.path.basename(path))
        return self._bosses

    def _read(self, text, file):
        out = []
        stack = []          # frames: {"t": "(" or "{", "fn", "arg", "key", "boss"}
        key = None          # the key of a "key =" just read
        named = None        # a boss whose table just opened: a comment on that line names it
        root = None         # the instance's ID
        last = None         # the token before
        toks = [m.group(0) for m in self.TOKEN.finditer(text)]

        def calls():
            return [f for f in reversed(stack) if f["t"] == "("]

        for n, tok in enumerate(toks):
            if tok.startswith("--"):
                if named is not None and not tok.startswith("--["):
                    named["name"] = named["name"] or tok[2:].strip()
                named = None
                continue
            if tok == "\n":
                named = None
                continue
            if tok == "(":
                fn = last if last and re.match(r"^[A-Za-z_]", last) else None
                nxt = toks[n + 1] if n + 1 < len(toks) else None
                # Hyjal Summit's multi-creature encounters now use n(header) instead of e(id).
                if root == 2981 and fn == "n" and nxt in self.HYJAL_HEADERS:
                    fn, nxt = "e", self.HYJAL_HEADERS[nxt]
                frame = {"t": "(", "fn": fn, "arg": nxt, "boss": None}
                if fn in self.ROOTS and nxt and nxt.isdigit():
                    root = int(nxt)
                if fn in ("e", "n", "o") and nxt and nxt.isdigit():
                    # a boss (or a chest: o()): not under a header of others, a quest, an item, an object
                    up = [f for f in calls() if f["fn"] not in self.WRAPPERS]
                    ok = all(f["fn"] in self.ROOTS or f["fn"] in self.PARTS
                             or (f["fn"] == "n" and not (f["arg"] or "").isdigit() and f["arg"] not in self.NOT_BOSSES)
                             or f["fn"] == "e" for f in up)
                    if ok:
                        top = fn != "o" and all(f["fn"] in self.ROOTS or f["fn"] in self.PARTS
                                                or (f["fn"] == "n" and not (f["arg"] or "").isdigit()
                                                    and f["arg"] not in self.NOT_TOP) for f in up)
                        boss = {"file": file, "root": root, "enc": int(nxt) if fn == "e" else None,
                                "npcs": [int(nxt)] if fn == "n" else [], "objects": [int(nxt)] if fn == "o" else [],
                                "chest": fn == "o", "name": None, "items": [], "top": top}
                        frame["boss"] = boss
                        out.append(boss)
                        # (a creature of an encounter: the Ring of Law's e() names its creatures, each with
                        # its own loot)
                        parent = next((f["boss"] for f in calls() if f["boss"]), None)
                        if parent is not None and fn == "n":
                            parent.setdefault("kids", []).append(boss)
                elif fn == "i" and nxt and nxt.isdigit():
                    up = [f for f in calls() if f["fn"] not in self.WRAPPERS]
                    if up and up[0]["boss"] and int(nxt) not in up[0]["boss"]["items"]:
                        up[0]["boss"]["items"].append(int(nxt))
                        frame["item_of"] = up[0]["boss"]
                stack.append(frame)
            elif tok == "{":
                frame = {"t": "{", "fn": None, "arg": None, "key": key, "boss": None}
                stack.append(frame)
                up = calls()
                if up and up[0]["boss"] and last == ",":
                    named = up[0]["boss"]
            elif tok in (")", "}"):
                if stack:
                    stack.pop()
            elif tok.isdigit():
                up = calls()
                boss = up[0]["boss"] if up else None
                inner = stack[-1] if stack else None
                if boss is not None:
                    if key in ("creatureID", "cr") and last == "=":
                        boss["npcs"].append(int(tok))
                    elif inner and inner["t"] == "{" and inner.get("key") in ("crs", "creatureIDs"):
                        boss["npcs"].append(int(tok))
            if tok == "=" and last and re.match(r"^[A-Za-z_]", last):
                key = last
                up = calls()
                if key in ("provider", "providers", "cost") and up and up[0].get("item_of"):
                    items = up[0]["item_of"]["items"]
                    if int(up[0]["arg"]) in items:
                        items.remove(int(up[0]["arg"]))
            elif tok not in ("{", "-") and not tok.isdigit():
                if last != "=":
                    key = None if tok in (",", ";", "}", ")") else key
            if tok != "-":
                last = tok
        # (an encounter with no loot of its own but its creatures' (kids): theirs)
        for b in out:
            if not b["items"] and b.get("kids"):
                for k in b["kids"]:
                    b["items"] += [i for i in k["items"] if i not in b["items"]]
        return out


if __name__ == "__main__":
    # tools/sources.py newest-build [cache]: the build tools/build_data.py reads by default
    if sys.argv[1:2] == ["newest-build"]:
        print(newest_build(sys.argv[2] if len(sys.argv) > 2 else "cache"))
    else:
        raise SystemExit("usage: tools/sources.py newest-build [cache]")
