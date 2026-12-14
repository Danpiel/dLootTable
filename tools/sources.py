# Readers for the data sources tools/build_data.py combines. Each one reads files that
# tools/fetch_sources.sh put in the cache folder; only the game's tables are fetched here, from
# wago.tools, when the cache lacks them.
#
#   Wago(cache, build)  the game client's tables (DB2) as CSV, for one build (newest_build: the
#                       newest one wago.tools has)
#   ForeverDB(folder)   Polestar's forever-db: quests, their links, NPCs, spawns (GPL-3.0)
#   EGLink(folder)      Efficient Games' EG Link output: observed loot, encounters, vendors,
#                       trainers, the server's quest records and creatures' looks (CC BY 4.0)
#   PfQuest(folder)     pfQuest's vanilla database: drop chances from VMaNGOS (MIT; the values GPL)
#   OpenMapData(folder) OpenMap's dungeon map tiles and boss places (MIT)
#   ATT(folder)         AllTheThings' database for WoW Forever: what the bosses drop (MIT)
#   QuestieTraces(folder) QuestieDB's WoW Forever item traces: which creatures and objects players saw
#                       each item drop from (no licence: the facts only, credited)
#   map_frames(cache)   where each dungeon floor's picture lies in the world (the game's tables)
import collections
import csv
import glob
import json
import os
import re
import sys
import time
import urllib.request

# The build the data was last built from by hand: the floor below newest_build's answer, and its
# answer when neither wago.tools nor the cache has a newer one.
BUILD = "1.60.1.71346"
PRODUCT = "wowf"
USER_AGENT = "dLootTable data build"
# (WoW Forever's client has the dungeons' floor pictures but not where in the world they lie; MoP
# Classic's tables still frame the same pictures, the client OpenMap takes its dungeon tiles from)
FRAMES_BUILD = "5.5.4.71317"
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
            req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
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

    def has(self, name):
        """whether wago.tools has (or the cache holds) the table for this build"""
        try:
            return len(self.rows(name)) > 0
        except (OSError, ValueError, SystemExit):
            return False


def version(build):
    return tuple(int(p) for p in build.split("."))


def newest_build(cache):
    """WoW Forever's newest client build whose tables wago.tools has: a new patch's items, bosses and
    names come in without a change here. Offline, the newest one the cache has tables of; never older
    than BUILD."""
    try:
        req = urllib.request.Request("https://wago.tools/api/builds", headers={"User-Agent": USER_AGENT})
        builds = json.load(urllib.request.urlopen(req, timeout=60)).get(PRODUCT) or []
        newer = sorted({b["version"] for b in builds if b.get("version") and version(b["version"]) > version(BUILD)},
                       key=version, reverse=True)
        # (a build wago.tools has only just seen may not have its tables yet: the one before it then)
        for build in newer[:3]:
            if Wago(cache, build).has("DungeonEncounter"):
                return build
        if not newer:
            return BUILD
    except (OSError, ValueError) as e:
        print("warning: wago.tools' builds: %s" % e, file=sys.stderr)
    found = [BUILD]
    folder = os.path.join(cache, "db2")
    for name in os.listdir(folder) if os.path.isdir(folder) else ():
        m = re.match(r"DungeonEncounter-(\d+\.\d+\.\d+\.\d+)\.csv$", name)
        if m and m.group(1).split(".")[0] == BUILD.split(".")[0]:
            found.append(m.group(1))
    return max(found, key=version)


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

    def displays(self):
        """creature -> its CreatureDisplayInfo ID (the likeliest of its looks), as the game's cache had it"""
        out = {}
        for data in self.load("creature_details.enUS"):
            for npc, c in data.get("creatures", {}).items():
                looks = [d for d in c.get("displays") or [] if d.get("displayId")]
                if looks:
                    out[int(npc)] = max(looks, key=lambda d: d.get("probability") or 0)["displayId"]
        return out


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


# (an entry with nothing in it is "  [17] = {}," on one line: only the multi-line ones match)
LUA_ENTRY = re.compile(r"^  \[(\d+)\] = \{\n(.*?)^  \},?$", re.S | re.M)
LUA_GROUP = re.compile(r'\["(\w)"\] = \{(.*?)\}', re.S)
LUA_PAIR = re.compile(r"\[(\d+)\] = ([0-9.]+)")


class GameCaches:
    """forever-db's place in a build without the private-server emulators' data (build_data.py
    --no-emulators): the creatures' names and ranks (0 normal, 1 elite, 2 rare elite, 3 boss, 4 rare)
    and the objects' names as EG Link's players' game caches had them (creature_details,
    object_details; a later build's over an earlier one's), and no spawns, drops, items or quests."""

    def __init__(self, eg):
        self.eg = eg

    def table(self, name):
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
        return [rows[i] for i in sorted(rows)]


class NoClassicTables:
    """pfQuest's place in a build without the private-server emulators' data: no classic loot tables"""

    items = {}
    refloot = {}

    def loot_by_unit(self):
        return {}

    def loot_by_object(self):
        return {}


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

    def loot_by_object(self):
        """object (a chest) -> { item: chance }, its reference loot too (a chest's loot is mostly there:
        the Gordok Tribute's)"""
        objects = collections.defaultdict(dict)
        refs = collections.defaultdict(dict)
        for item, e in self.items.items():
            for obj, chance in e.get("O", {}).items():
                objects[obj][item] = max(objects[obj].get(item, 0), chance)
            for ref, chance in e.get("R", {}).items():
                refs[ref][item] = chance
        for ref, e in self.refloot.items():
            for obj in e.get("O", {}):
                for item, chance in refs.get(ref, {}).items():
                    objects[obj].setdefault(item, chance)
        return objects

    def vendors_of(self, item):
        return list(self.items.get(item, {}).get("V", {}).keys())

    def droppers_of(self, item):
        return self.items.get(item, {}).get("U", {})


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


class ATT:
    """AllTheThings' database for WoW Forever (.contrib/.db/forever, MIT), its dungeons and raids: the
    items listed under each boss, an encounter (e(<encounter>)) or a creature (n(<creature>)), and the
    creatures it names for them. Only the items right under a boss count: those under a quest, an item
    (a token's rewards), an object or a vendor don't drop from it, nor those it says come from something
    else (provider) or are bought (cost)."""

    # (a header whose creatures aren't bosses, or whose items aren't a boss's own)
    NOT_BOSSES = {"QUESTS", "VENDORS", "FACTIONS", "ACHIEVEMENTS", "REWARDS", "PROFESSIONS", "TREASURES",
                  "SPECIAL", "RARES", "ZONE_DROPS", "COMMON_BOSS_DROPS"}
    # (calls that only wrap what's in them: a class's or a difficulty's part of a boss's loot)
    WRAPPERS = {"cl", "d", "r", "header", "createHeader", "filter", "bubbleDown", "bubbleDownClassicRep", "merge"}
    ROOTS = {"instanceroot", "inst", "root"}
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

    def bosses(self):
        """[{file, root, enc (None for a creature's), npcs, name, items, top}] in each file's order; root: the
        ID its instance is listed under (the game's map for WoW Forever's own instances, the encounter
        journal's instance for the classic ones); top: a boss of the instance itself (not a rare, a vendor or
        a quest's creature)"""
        out = []
        for path in sorted(glob.glob(os.path.join(self.dir, "*.lua"))):
            with open(path, encoding="utf-8") as f:
                out += self._read(f.read(), os.path.basename(path))
        return out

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
                frame = {"t": "(", "fn": fn, "arg": nxt, "boss": None}
                if fn in self.ROOTS and nxt and nxt.isdigit():
                    root = int(nxt)
                if fn in ("e", "n") and nxt and nxt.isdigit():
                    # a boss: not under a header of others, a quest, an item, an object
                    up = [f for f in calls() if f["fn"] not in self.WRAPPERS]
                    ok = all(f["fn"] in self.ROOTS or (f["fn"] == "n" and not (f["arg"] or "").isdigit()
                                                       and f["arg"] not in self.NOT_BOSSES)
                             or f["fn"] == "e" for f in up)
                    if ok:
                        top = all(f["fn"] in self.ROOTS or (f["fn"] == "n" and not (f["arg"] or "").isdigit())
                                  for f in up)
                        boss = {"file": file, "root": root, "enc": int(nxt) if fn == "e" else None,
                                "npcs": [] if fn == "e" else [int(nxt)], "name": None, "items": [], "top": top}
                        frame["boss"] = boss
                        out.append(boss)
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
        return out


if __name__ == "__main__":
    # tools/sources.py newest-build [cache]: the build tools/build_data.py reads by default
    if sys.argv[1:2] == ["newest-build"]:
        print(newest_build(sys.argv[2] if len(sys.argv) > 2 else "cache"))
    else:
        raise SystemExit("usage: tools/sources.py newest-build [cache]")
