#!/usr/bin/env python3
"""The addon's own maps of WoW Forever's own dungeons (Media/Maps/own_<map>_<floor>.blp), for those the
game has no map of and for players without OpenMap. tools/own_maps.json says which, and the part of the
instance each picture shows (its rect, in world yards), so tools/build_data.py knows where on it a boss is.

  minimap: what the game's own minimap draws there (the rooms' and the terrain's minimap pictures), read
    from an install of the game by OpenMap's tools (MIT, github.com/openmap-world/openmap:
    tools/map-dungeons/minimap.py). Blizzard's art (NOTICE.md).
  sketch: a dungeon whose files the game's client keeps encrypted: they're left alone, and its rooms are
    drawn from where creatures were fought and seen (EG Link's combat logs, CC BY 4.0).
  picture: a picture the player made, tools/stitch_minimap.py's of their own screenshots: "file", its path,
    and the rect it covers.

    python3 tools/build_own_maps.py [--cache cache] [--openmap ../openmap] [--wow "E:/World of Warcraft"] [map ...]

Needs numpy and Pillow. Then tools/build_data.py, which writes them and the bosses on them into Data/Maps.lua.
"""

import argparse
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from build_maps import ART_H, ART_W, OUT, TEX_H, TEX_W, write_blp_dxt1  # noqa: E402
from sources import BUILD, EGLink  # noqa: E402

CONFIG = os.path.join(HERE, "own_maps.json")
BACK = (24, 20, 15)
ROOM = (92, 78, 56)
EDGE = (176, 146, 98)
SCALE = 3       # (a sketch is drawn this many times larger, then made smaller: smooth edges)


def points(eg, mid):
    """where creatures were fought, seen and died in the instance: [(east, south)] in yards"""
    out = []
    for data in eg.load("encounters"):
        for e in data.get("encounters", {}).values():
            out += [(p.get("x"), p.get("y")) for p in e.get("positions") or [] if p.get("map") == mid]
    for data in eg.load("creatures"):
        for c in data.get("creatures", {}).values():
            out += [(p.get("x"), p.get("y")) for p in (c.get("combatLog") or {}).get("positions") or [] if p.get("map") == mid]
            out += [(p.get("worldX"), p.get("worldY")) for p in c.get("positions") or [] if p.get("instance") == mid]
    return sorted({(-y, -x) for x, y in out if x is not None and y is not None})


def spans(pts, longest):
    """the shortest lines that join the points (a spanning tree), none longer than that many yards: the way
    from one room to the next"""
    out, left = [], list(range(1, len(pts)))
    near = {i: (math.dist(pts[0], pts[i]), 0) for i in left}
    while left:
        i = min(left, key=lambda k: near[k][0])
        d, j = near.pop(i)
        left.remove(i)
        if d <= longest:
            out.append((pts[j], pts[i]))
        for k in left:
            e = math.dist(pts[i], pts[k])
            if e < near[k][0]:
                near[k] = (e, i)
    return out


def sketch(floor, pts):
    w0, n0, e0, s0 = floor["rect"]
    w, h = ART_W * SCALE, ART_H * SCALE
    k = w / (e0 - w0)
    at = lambda p: ((p[0] - w0) * k, (p[1] - n0) * k)
    # (rooms as wide as the page allows them to look: about a fortieth of it)
    room = floor.get("room") or (e0 - w0) / 42
    pts = [p for p in pts if w0 <= p[0] <= e0 and n0 <= p[1] <= s0]
    mask = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(mask)
    for a, b in spans(pts, floor.get("join") or room * 7):
        d.line([at(a), at(b)], fill=255, width=int(room * k * 0.9))
    r = room * k
    for p in pts:
        x, y = at(p)
        d.ellipse((x - r, y - r, x + r, y + r), fill=255)
    # (blurred and cut again: the circles run together into rooms)
    soft = np.asarray(mask.filter(ImageFilter.GaussianBlur(r * 0.5)), np.float32) / 255
    out = np.empty((h, w, 3), np.float32)
    out[:] = BACK
    out[soft > 0.42] = EDGE
    out[soft > 0.58] = ROOM
    return Image.fromarray(out.astype(np.uint8)).resize((ART_W, ART_H), Image.LANCZOS)


class Minimaps:
    """the game's minimap pictures, through OpenMap's tools"""

    def __init__(self, openmap, wow, cache):
        sys.path.insert(0, os.path.join(openmap, "tools", "map-dungeons"))
        import minimap
        minimap.BUILD = BUILD
        read = minimap.blp

        def blp(data):
            # (a room's picture has plain white, or one plain green, where it has nothing)
            img = np.array(read(data))
            r, g, b = (img[..., i].astype(int) for i in range(3))
            img[(r >= 240) & (g >= 240) & (b >= 240)] = 0
            img[(abs(r - 74) <= 14) & (abs(g - 186) <= 14) & (abs(b - 57) <= 14)] = 0
            return Image.fromarray(img)

        minimap.blp = blp
        self.mod, self.wow = minimap, wow
        self.cache = os.path.join(cache, "minimap")
        os.makedirs(self.cache, exist_ok=True)

    def draw(self, mid, floor):
        o = self.mod.O
        rect = [v + o for v in floor["rect"]]
        img, _ = self.mod.load(self.cache, self.wow, mid).draw(dict(floor, rect=rect))
        return img.resize((ART_W, ART_H), Image.LANCZOS)


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--cache", default="cache")
    ap.add_argument("--openmap", default=os.path.join(os.path.dirname(os.path.dirname(HERE)), "openmap"))
    ap.add_argument("--wow", default="E:/World of Warcraft")
    ap.add_argument("--preview", help="a folder for the pictures as PNG too")
    ap.add_argument("maps", nargs="*", type=int)
    args = ap.parse_args()
    config = json.load(open(CONFIG, encoding="utf-8"))["own"]
    eg, minimaps = EGLink(os.path.join(args.cache, "eg-link")), None
    os.makedirs(OUT, exist_ok=True)
    for key, inst in sorted(config.items()):
        mid = int(key)
        if args.maps and mid not in args.maps:
            continue
        for i, floor in enumerate(inst["floors"], 1):
            if floor["kind"] == "minimap":
                minimaps = minimaps or Minimaps(args.openmap, args.wow, args.cache)
                pic = minimaps.draw(mid, floor)
            elif floor["kind"] == "picture":
                with Image.open(os.path.join(os.path.dirname(HERE), floor["file"])) as img:
                    img = img.convert("RGBA").resize((ART_W, ART_H), Image.LANCZOS)
                pic = Image.new("RGBA", img.size, BACK + (255,))
                pic.alpha_composite(img)
            else:
                pic = sketch(floor, points(eg, mid))
            tex = np.zeros((TEX_H, TEX_W, 3), np.uint8)
            tex[:, :ART_W] = np.asarray(pic.convert("RGB"))
            tex[:, ART_W:] = tex[:, ART_W - 1:ART_W]
            write_blp_dxt1(os.path.join(OUT, "own_%d_%d.blp" % (mid, i)), tex)
            if args.preview:
                pic.save(os.path.join(args.preview, "own_%d_%d.png" % (mid, i)))
            print("  own_%d_%d (%s, %s)" % (mid, i, inst["name"], floor["kind"]), flush=True)


if __name__ == "__main__":
    main()
