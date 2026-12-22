#!/usr/bin/env python3
"""A map of a dungeon out of the player's own screenshots: Chain Reaction Companion's /cr mapshots has the
game take one every few steps, and notes where on the screen the minimap was. This cuts the minimap out of
each (nothing else of a screenshot is read into the map) and joins the pieces by what they show, for the
game tells no position inside dungeons.

    python3 tools/stitch_minimap.py [--wow "E:/World of Warcraft/_forever_"] [--out cache/shots]
        [--map 2994] [--zone "Cell Block"]

Writes <map>_<walk>_<piece>.png, north up, and says how many yards a pixel is. A walk that went up or down
stairs, over rooms of another floor, comes out better with --zone, one floor's sub-zones at a time. The
screenshots are only read, never changed or deleted. Needs numpy and Pillow.
"""

import argparse
import datetime
import glob
import os
import re
import sys

import numpy as np
from PIL import Image

PX = 2.0            # (pixels a yard on the map)
EDGE = 0.90         # (the part of the round minimap's radius used: its rim has the border and the buttons)
ARROW = 0.12        # (the middle of it is the player's arrow: left to the other pieces)
SURE = 6.0          # (a match has to stand out from the rest of the comparison this many times)
FORMAT = "%m%d%y_%H%M%S"


def lua_value(s, i=0):
    """a value of a SavedVariables file from s[i:], and where it ends"""
    skip = re.compile(r"(?:\s+|--[^\n]*)*")
    i = skip.match(s, i).end()
    if s[i] == "{":
        out, n, i = {}, 0, i + 1
        while True:
            i = skip.match(s, i).end()
            if s[i] == "}":
                return out, i + 1
            m = re.compile(r'\[(?:"((?:[^"\\]|\\.)*)"|(-?[\d.]+))\]\s*=').match(s, i)
            if m:
                key, i = (m[1] if m[1] is not None else float(m[2])), m.end()
            else:
                n += 1
                key = float(n)
            out[key], i = lua_value(s, i)
            i = skip.match(s, i).end()
            if s[i] in ",;":
                i += 1
    if s[i] == '"':
        m = re.compile(r'"((?:[^"\\]|\\.)*)"', re.S).match(s, i)
        return re.sub(r"\\(.)", r"\1", m[1]), m.end()
    m = re.compile(r"[^\s,;}]+").match(s, i)
    word = m[0]
    return {"true": True, "false": False, "nil": None}.get(word, float(word) if re.match(r"-?[\d.]", word) else word), m.end()


def shots(wow):
    """the noted shots of every account of the install, in order"""
    out = []
    for path in glob.glob(os.path.join(glob.escape(wow), "WTF", "Account", "*", "SavedVariables", "ChainReactionCompanion.lua")):
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read()
        m = re.search(r"^ChainReactionCompanionMapShots = ", text, re.M)
        if m:
            noted = lua_value(text, m.end())[0].get("shots") or {}
            out += [noted[k] for k in sorted(noted)]
    return [s for s in out if isinstance(s, dict) and s.get("at") and len(s.get("rect") or {}) == 4]


def picture(wow, at):
    """the screenshot taken then: its name has the second it was written in, which may be the next one or two"""
    t = datetime.datetime.strptime(at, FORMAT)
    for late in (0, 1, 2):
        for ext in ("jpg", "png", "tga"):
            path = os.path.join(wow, "Screenshots", "WoWScrnShot_%s.%s" % ((t + datetime.timedelta(seconds=late)).strftime(FORMAT), ext))
            if os.path.exists(path):
                return path
    return None


def cut(path, shot):
    """the minimap out of a screenshot, PX pixels a yard: an array, its middle the player"""
    r = shot["rect"]
    with Image.open(path) as img:
        w, h = img.size
        box = [r[1.0] * w, r[2.0] * h, r[3.0] * w, r[4.0] * h]
        yards = 2 * (shot.get("radius") or (box[2] - box[0]) / 2 / PX)
        size = max(16, int(round(yards * PX)))
        return np.asarray(img.convert("RGB").resize((size, size), Image.LANCZOS, box=box), np.float32)


def disc(size, inner=0.0):
    y, x = np.mgrid[:size, :size]
    d = np.hypot(x - (size - 1) / 2, y - (size - 1) / 2) / (size / 2)
    return (d < EDGE) & (d >= inner)


def offset(a, b, far):
    """how far right and down b's middle lies from a's, in pixels, by what both show (the best match of all
    shifts up to far); and how many times it stands out"""
    n = 2 * max(a.shape[0], b.shape[0])

    def ready(img):
        g = img.mean(-1)
        mask = disc(len(g), ARROW)
        out = np.zeros((n, n), np.float32)
        # (what changes from spot to spot, not how bright it is: the light differs from one shot to the next)
        gy, gx = np.gradient(np.where(mask, g, g[mask].mean()))
        s = (n - len(g)) // 2
        inside = disc(len(g), ARROW * 1.5) & (np.pad(mask, 2)[4:, 2:-2] & np.pad(mask, 2)[:-4, 2:-2])
        out[s:s + len(g), s:s + len(g)] = np.where(inside, np.hypot(gx, gy), 0)
        out[out > 0] -= out[out > 0].mean() if (out > 0).any() else 0
        return out

    fa, fb = np.fft.rfft2(ready(a)), np.fft.rfft2(ready(b))
    c = np.fft.fftshift(np.fft.irfft2(fa * np.conj(fb), s=(n, n)))
    y, x = np.mgrid[:n, :n] - n // 2
    c = np.where(np.hypot(x, y) <= far, c, -np.inf)
    j, i = np.unravel_index(np.argmax(c), c.shape)
    fine = c[np.isfinite(c)]
    return i - n // 2, j - n // 2, float((c[j, i] - np.median(fine)) / (fine.std() + 1e-6))


def join(pieces):
    """[(array, right, down)] -> one picture: where pieces overlap, their mean, a piece's middle counting most"""
    x0 = min(x - len(a) / 2 for a, x, _ in pieces)
    y0 = min(y - len(a) / 2 for a, _, y in pieces)
    w = int(max(x + len(a) / 2 for a, x, _ in pieces) - x0) + 2
    h = int(max(y + len(a) / 2 for a, _, y in pieces) - y0) + 2
    total, weight = np.zeros((h, w, 3), np.float32), np.zeros((h, w), np.float32)
    for a, x, y in pieces:
        n = len(a)
        yy, xx = np.mgrid[:n, :n]
        d = np.hypot(xx - (n - 1) / 2, yy - (n - 1) / 2) / (n / 2)
        # (the arrow's spot only where no other piece has it)
        part = np.where(d < EDGE, 1.05 - d, 0) * np.where(d < ARROW, 1e-3, 1)
        i, j = int(round(x - n / 2 - x0)), int(round(y - n / 2 - y0))
        total[j:j + n, i:i + n] += a * part[..., None]
        weight[j:j + n, i:i + n] += part
    out = np.dstack([total / np.maximum(weight, 1e-6)[..., None], np.where(weight > 0, 255, 0)])
    return Image.fromarray(np.clip(out, 0, 255).astype(np.uint8), "RGBA")


def walks(wow, noted):
    """the shots joined: [(map, name, walk, [(array, right, down)])], a new piece where one doesn't match the last"""
    out, last = [], None
    for s in noted:
        path = picture(wow, s["at"])
        if not path:
            print("  no screenshot of %s" % s["at"])
            last = None
            continue
        a = cut(path, s)
        key = (int(s.get("instance") or 0), int(s.get("walk") or 0))
        at = None
        if last and last[0] == key and s.get("moved") is not None:
            # (as the crow flies no further than the player went, and a few yards for the measuring)
            dx, dy, sure = offset(last[1], a, (s["moved"] * 1.15 + 6) * PX)
            if sure >= SURE:
                at = (last[2] + dx, last[3] + dy)
        if at is None:
            at = (0, 0)
            out.append((key[0], s.get("name") or "?", key[1], []))
        out[-1][3].append((a, at[0], at[1]))
        last = (key, a, at[0], at[1])
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--wow", default="E:/World of Warcraft/_forever_")
    ap.add_argument("--out", default=os.path.join("cache", "shots"))
    ap.add_argument("--map", type=int, help="only this instance map")
    ap.add_argument("--zone", action="append", help="only shots in this sub-zone (more than one: again)")
    args = ap.parse_args()
    noted = [s for s in shots(args.wow) if (not args.map or s.get("instance") == args.map)
             and (not args.zone or s.get("zone") in args.zone)]
    if not noted:
        sys.exit("no shots noted: /cr mapshots in the game, walk through a dungeon, then /reload or log out")
    os.makedirs(args.out, exist_ok=True)
    count = {}
    for mid, name, walk, pieces in walks(args.wow, noted):
        count[(mid, walk)] = n = count.get((mid, walk), 0) + 1
        path = os.path.join(args.out, "%d_%d_%d.png" % (mid, walk, n))
        join(pieces).save(path)
        print("  %s: %s, %d shots, %.1f pixels a yard" % (path, name, len(pieces), PX))


if __name__ == "__main__":
    main()
