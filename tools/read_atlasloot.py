#!/usr/bin/env python3
"""Takes the facts of AtlasLoot Forever's dungeon and raid loot into tools/atlasloot.json, which
tools/build_data.py reads: for each instance, its bosses and trash and the items AtlasLoot lists for
them. Nothing else: no drop rates, no text, no layout.

AtlasLoot Forever is AtlasLoot Classic for WoW: Forever by Sliccer (CurseForge project 1422985,
GPL-2.0). CurseForge has no key-free download, so this reads a copy installed in the game (through
Forever Addons) or unpacked anywhere:

    python3 tools/read_atlasloot.py "<AddOns>/AtlasLootClassic_DungeonsAndRaids" [tools/atlasloot.json]

Its data.lua is read as data, never run: data["Key"] = { ... } tables, as WoW: Forever loads them
(isForever is true: `isForever and A or B` is A, an `if isForever then` block is read and an `if not
isForever then` block skipped; GetForVersion(a, b) is a; AL["x"] is "x"; a local table by its name).
Each boss's items are the item IDs in its difficulties' lists ({ slot, itemID }, or "i<itemID>"); the
lists AtlasLoot marks ExtraList (keys, sets, books) are left out, but for the trash's."""

import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from sources import LuaData  # (its tokenizer only)

# (LuaData's tokens, and the dots and colons of a.b, a:b() and the .. operator)
TOKEN = re.compile(LuaData.TOKEN.pattern.replace(r"[(){}=,;\n-]", r"\.\.|[(){}=,;\n\-.:]"), re.S)
FOREVER_CONTENT = ("FOREVER_DUNGEON_CONTENT", "FOREVER_RAID_CONTENT")


class Truth:
    """isForever (true) or not isForever (false): a condition's value"""

    def __init__(self, v):
        self.v = v


class Reader:
    """The data["Key"] = {...} tables of an AtlasLoot data file: data, {key: table}; a table is
    {"keys": {name: value}, "items": [values]}, a name ("name", text)"""

    def __init__(self, text):
        self.toks = [m.group(0) for m in TOKEN.finditer(text)]
        self.toks = [t for t in self.toks if t != "\n" and not t.startswith("--")]
        self.pos = 0
        self.locals = {}
        self.data = {}

    def tok(self, k=0):
        p = self.pos + k
        return self.toks[p] if p < len(self.toks) else None

    def run(self):
        while self.pos < len(self.toks):
            t = self.tok()
            if t == "if":
                cond = []
                self.pos += 1
                while self.tok() not in ("then", None):
                    cond.append(self.tok())
                    self.pos += 1
                self.pos += 1
                if cond == ["not", "isForever"]:
                    self.skip_block()
            elif t == "local" and self.tok(2) == "=" and self.tok(3) == "{":
                name = self.tok(1)
                self.pos += 3
                self.locals[name] = self.expr()
            elif t == "data" and (self.tok(1) or "")[:1] == '"' and self.tok(2) == "=":
                key = self.tok(1)[1:-1]
                self.pos += 3
                self.data[key] = self.expr()
            elif t == "function":
                self.skip_block()
            else:
                self.pos += 1
        return self.data

    def skip_block(self):
        depth = 1
        while self.pos < len(self.toks) and depth:
            t = self.tok()
            if t in ("if", "function", "do"):
                depth += 1
            elif t == "end":
                depth -= 1
            self.pos += 1

    @staticmethod
    def truthy(v):
        if isinstance(v, Truth):
            return v.v
        return v is not None and v is not False

    def expr(self):
        v = self.unary()
        while self.tok() in ("and", "or", ".."):
            op = self.tok()
            self.pos += 1
            rhs = self.unary()
            if op == "and":
                v = rhs if self.truthy(v) else None
            elif op == "or":
                v = v if self.truthy(v) else rhs
            else:
                v = v if isinstance(v, str) else None   # ("Name" .. LTNX: the name)
        return v

    def unary(self):
        t = self.tok()
        if t is None:
            return None
        if t == "not":
            self.pos += 1
            return Truth(not self.truthy(self.unary()))
        if t == "{":
            return self.table()
        if t == "-":
            self.pos += 1
            v = self.unary()
            return -v if isinstance(v, (int, float)) else None
        if t[0].isdigit():
            self.pos += 1
            return float(t) if "." in t else int(t)
        if t[0] in "\"'":
            self.pos += 1
            return t[1:-1]
        if t == "(":
            self.pos += 1
            v = self.expr()
            if self.tok() == ")":
                self.pos += 1
            return v
        if t[:1].isalpha() or t[:1] == "_":
            self.pos += 1
            if t in ("AL", "ALIL") and (self.tok() or "")[:1] == '"':     # (AL["x"]: brackets aren't tokens)
                s = self.tok()[1:-1]
                self.pos += 1
                return s
            while self.tok() in (".", ":") and (self.tok(1) or "")[:1].isalpha():
                t += self.tok() + self.tok(1)
                self.pos += 2
            if self.tok() == "(":
                self.pos += 1
                args = []
                while self.tok() not in (")", None):
                    if self.tok() == ",":
                        self.pos += 1
                        continue
                    args.append(self.expr())
                self.pos += 1
                return (args[0] if args else None) if t == "GetForVersion" else None
            if t == "isForever":
                return Truth(True)
            if t in ("nil", "false"):
                return None
            if t == "true":
                return True
            if t in self.locals:
                return self.locals[t]
            return ("name", t)
        self.pos += 1
        return None

    def table(self):
        out = {"keys": {}, "items": []}
        self.pos += 1
        while True:
            t = self.tok()
            if t is None:
                return out
            if t == "}":
                self.pos += 1
                return out
            if t in (",", ";"):
                self.pos += 1
                continue
            if (t[:1].isalpha() or t[:1] == "_" or t[:1].isdigit() or t[:1] == '"') and self.tok(1) == "=" \
                    and self.tok(2) != "=":
                self.pos += 2
                out["keys"][t[1:-1] if t[0] == '"' else int(t) if t.isdigit() else t] = self.expr()
            else:
                v = self.expr()
                if v is not None:
                    out["items"].append(v)


def item_ids(lst):
    out = []
    for e in lst.get("items", []) if isinstance(lst, dict) else []:
        if isinstance(e, dict) and len(e["items"]) >= 2:
            v = e["items"][1]
            if isinstance(v, str) and re.fullmatch(r"i?\d+", v):
                v = int(v.lstrip("i"))
            if isinstance(v, int) and v > 0 and v not in out:
                out.append(v)
    return out


def instances(path):
    """[{key, name, instance (the map's ID where AtlasLoot gives it), forever (one of WoW Forever's own
    or reworked instances), bosses: [{name, npcs, items, trash}]}], in the file's order"""
    out = []
    for key, inst in Reader(open(path, encoding="utf-8").read()).run().items():
        if not isinstance(inst, dict) or not isinstance(inst["keys"].get("items"), dict):
            continue
        k = inst["keys"]
        content = k.get("ContentType")
        bosses = []
        for b in k["items"]["items"]:
            if not isinstance(b, dict):
                continue
            bk = b["keys"]
            name = bk.get("name") if isinstance(bk.get("name"), str) else None
            trash = bool(name and re.search(r"\btrash\b", name, re.I))
            if bk.get("ExtraList") and not trash:
                continue
            items = []
            for dk, dv in bk.items():
                if isinstance(dk, str) and dk.endswith("_DIFF"):
                    items += [i for i in item_ids(dv) if i not in items]
            npc = bk.get("npcID")
            npcs = [npc] if isinstance(npc, int) else \
                [x for x in npc["items"] if isinstance(x, int)] if isinstance(npc, dict) else []
            if items:
                bosses.append({"name": name, "npcs": npcs, "items": items, "trash": trash})
        if bosses:
            out.append({"key": key, "name": k.get("name") if isinstance(k.get("name"), str) else key,
                        "instance": k.get("InstanceID") if isinstance(k.get("InstanceID"), int) else None,
                        "forever": isinstance(content, tuple) and content[1] in FOREVER_CONTENT,
                        "bosses": bosses})
    return out


def version(folder):
    toc = os.path.join(os.path.dirname(os.path.abspath(folder)), "AtlasLootClassic", "AtlasLootClassic.toc")
    for name in (toc, os.path.join(folder, "AtlasLootClassic_DungeonsAndRaids.toc")):
        if os.path.exists(name):
            m = re.search(r"^## Version:\s*(.+)$", open(name, encoding="utf-8", errors="replace").read(), re.M)
            if m:
                return m.group(1).strip()
    return None


def write(data, path):
    """one instance's header and each of its bosses on a line of its own: diffs stay readable"""
    lines = ["{", '"source": %s,' % json.dumps(data["source"]), '"instances": [']
    for n, inst in enumerate(data["instances"]):
        head = {k: inst[k] for k in ("key", "name", "instance", "forever")}
        lines.append("  " + json.dumps(head)[:-1] + ', "bosses": [')
        for m, b in enumerate(inst["bosses"]):
            lines.append("    " + json.dumps(b) + ("," if m < len(inst["bosses"]) - 1 else ""))
        lines.append("  ]}" + ("," if n < len(data["instances"]) - 1 else ""))
    lines += ["]", "}"]
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")


def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    folder = sys.argv[1]
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "atlasloot.json")
    data = {"source": {"name": "AtlasLoot Forever (AtlasLoot Classic for WoW: Forever) by Sliccer",
                       "url": "https://www.curseforge.com/wow/addons/atlasloot-forever",
                       "licence": "GPL-2.0", "version": version(folder),
                       "taken": "the item IDs each boss and trash list has (facts only)"},
            "instances": instances(os.path.join(folder, "data.lua"))}
    write(data, out)
    print("%s: %d instances, %d bosses, %d items (AtlasLoot %s)" % (
        out, len(data["instances"]), sum(len(i["bosses"]) for i in data["instances"]),
        sum(len(b["items"]) for i in data["instances"] for b in i["bosses"]), data["source"]["version"]))


if __name__ == "__main__":
    main()
