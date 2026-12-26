#!/usr/bin/env python3
"""A map of a dungeon out of the player's own screenshots: Chain Reaction Companion's /cr mapshots has the
game take one every few steps, and notes where on the screen the minimap was. This cuts the minimap out of
each (nothing else of a screenshot is read into the map) and joins the pieces by what they show, for the
game tells an addon no position inside dungeons.

    python3 tools/stitch_minimap.py [--wow "E:/World of Warcraft/_forever_"] [--out cache/shots]
        [--map 2994] [--zone "Cell Block"] [--no-log]

Writes <map>_<walk>_<piece>.png, north up, and says how many yards a pixel is. The combat log does tell
where the player was, whenever they cast or were hit: with a log of the walk (Logs/*WoWCombatLog*.txt,
advanced logging on) every walk of a dungeon comes into one picture, <map>.png, 3:2, at its place in the
world, and its rect is printed for tools/own_maps.json. A walk that went up or down stairs, over rooms of
another floor, comes out better with --zone, one floor's sub-zones at a time. The screenshots and the logs
are only read, never changed or deleted. Needs numpy and Pillow.
"""

import argparse
import bisect
import datetime
import glob
import math
import os
import re
import sys

import numpy as np
from PIL import Image

PX = 2.0            # (pixels a yard on the map)
EDGE = 0.90         # (the part of the round minimap's radius used: its rim has the border and the buttons)
ARROW = 0.12        # (the middle of it is the player's arrow: left to the other pieces)
SURE = 6.0          # (a match has to stand out from the rest of the comparison this many times)
GAP = 6.0           # (seconds between two of the log's positions at most, for one between them)
FAST = 16.0         # (yards a second no player runs: further than that, a loading screen or a portal lies between)
OFF = 14.0          # (yards the log's place of a shot may be wrong: its second, not its moment, is noted)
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


def offset(a, b, far, about=(0, 0)):
    """how far right and down b's middle lies from a's, in pixels, by what both show (the best match of all
    shifts up to far from the one it should be about); and how many times it stands out"""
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
    c = np.where(np.hypot(x - about[0], y - about[1]) <= far, c, -np.inf)
    j, i = np.unravel_index(np.argmax(c), c.shape)
    fine = c[np.isfinite(c)]
    return i - n // 2, j - n // 2, float((c[j, i] - np.median(fine)) / (fine.std() + 1e-6))


STAMP = re.compile(r"(\d+)/(\d+)/(\d+) (\d+):(\d+):(\d+)\.(\d{3})")
MINE = re.compile(r'(Player-[0-9A-F-]+),"[^"]*",0x511,')
PLACE = re.compile(r",(Player-[0-9A-F-]+),0{16},(?:-?[\d|]+,)+?(-?\d+\.\d\d),(-?\d+\.\d\d),-?\d+,-?\d+\.\d+,\d+")


def trail(wow, noted):
    """where the logs of those days say the player was in the shots' instances: {map: [(time, east, south)]}"""
    if not noted:
        return {}
    times = [datetime.datetime.strptime(s["at"], FORMAT) for s in noted]
    first, last = min(times), max(times)
    maps, out = {int(s.get("instance") or 0) for s in noted}, {}
    for path in sorted(glob.glob(os.path.join(glob.escape(wow), "Logs", "**", "*WoWCombatLog*.txt"), recursive=True)):
        if datetime.datetime.fromtimestamp(os.path.getmtime(path)) < first:
            continue
        inside, me = None, None
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                if "  ZONE_CHANGE," in line:
                    mid = int(line.split(",")[1])
                    inside = mid if mid in maps else None
                    continue
                if inside is None:
                    continue
                if me is None:
                    m = MINE.search(line)
                    me = m and m[1]
                if not me or me not in line:
                    continue
                m = PLACE.search(line)
                d = m and m[1] == me and STAMP.match(line)
                if not d:
                    continue
                mo, da, ye, ho, mi, se, ms = map(int, d.groups())
                t = datetime.datetime(ye, mo, da, ho, mi, se, ms * 1000)
                if first - datetime.timedelta(minutes=1) <= t <= last + datetime.timedelta(minutes=1):
                    out.setdefault(inside, []).append((t.timestamp(), -float(m[3]), -float(m[2])))
    return {mid: sorted(set(v)) for mid, v in out.items()}


def spot(way, at):
    """(east, south) of the player at that second, between the log's positions round it, or None"""
    t = datetime.datetime.strptime(at, FORMAT).timestamp() + 0.5
    i = bisect.bisect_left(way, (t,))
    a, b = way[i - 1] if i > 0 else None, way[i] if i < len(way) else None
    if a and b and b[0] - a[0] <= GAP and math.dist(a[1:], b[1:]) <= FAST * max(1, b[0] - a[0]):
        k = (t - a[0]) / ((b[0] - a[0]) or 1)
        return a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k
    for p in (a, b):
        if p and abs(p[0] - t) <= 1:
            return p[1], p[2]
    return None


def placed(wow, noted, way):
    """the shots of one instance at their places in the world: [(array, right, down)], pixels from the map's
    middle. Each is where the log has the player, moved to where it matches the shots round it; one the log
    has no place for is placed by its matches, or left out"""
    cuts = []
    for s in noted:
        path = picture(wow, s["at"])
        if path:
            cuts.append((s, cut(path, s), spot(way, s["at"])))
        else:
            print("  no screenshot of %s" % s["at"])
    n, rows, want, weight = len(cuts), [], [], []

    def say(ij, value, w):
        rows.append(ij)
        want.append(value)
        weight.append(w)

    known = [i for i in range(n) if cuts[i][2]]
    for i in known:
        say((i, None), [v * PX for v in cuts[i][2]], 1 / 4.0)
    held, joins = {i: i for i in range(n)}, 0

    def root(i):
        while held[i] != i:
            i = held[i]
        return i

    for i in range(n):
        s, a, here = cuts[i]
        reach = len(a) / 2
        pairs = []
        if i + 1 < n and not (here and cuts[i + 1][2]) and cuts[i + 1][0].get("walk") == s.get("walk"):
            moved = cuts[i + 1][0].get("moved")
            if moved is not None:
                pairs.append((i + 1, (0, 0), (moved * 1.15 + 6) * PX))
        if here:
            near = sorted((math.dist(here, cuts[j][2]), j) for j in known if j > i)
            for d, j in near[:8]:
                if d * PX <= reach * 1.1:
                    pairs.append((j, [(q - p) * PX for p, q in zip(here, cuts[j][2])], OFF * PX))
        for j, about, far in pairs:
            dx, dy, sure = offset(a, cuts[j][1], far, about)
            if sure >= SURE:
                say((i, j), (dx, dy), 1.0)
                held[root(i)] = root(j)
                joins += 1
    if not known:
        return []
    good = {root(i) for i in known}
    use = [i for i in range(n) if root(i) in good]
    col = {i: k for k, i in enumerate(use)}
    keep = [k for k, (i, _) in enumerate(rows) if i in col]
    m, v, w = np.zeros((len(keep), len(use))), np.array([want[k] for k in keep], float), np.array([weight[k] for k in keep])
    for r, k in enumerate(keep):
        i, j = rows[k]
        m[r, col[i]] = 1 if j is None else -1
        if j is not None:
            m[r, col[j]] = 1
    at = np.linalg.lstsq(m * w[:, None], v * w[:, None], rcond=None)[0]
    # (a wrong match or a wrong place pulls the rest: what is far off counts less, a few times over)
    for _ in range(8):
        miss = np.hypot(*(m @ at - v).T) * w
        k = w / np.maximum(1, miss / 3)
        at = np.linalg.lstsq(m * k[:, None], v * k[:, None], rcond=None)[0]
    far = [math.dist(at[col[i]] / PX, cuts[i][2]) for i in known]
    print("  %d shots, %d with a place in the log, %d matches; %d left out; a shot is %.1f yards from the log's place (median)"
          % (n, len(known), joins, n - len(use), float(np.median(far))))
    return [(cuts[i][1], at[col[i]][0], at[col[i]][1]) for i in use]


def page(pieces):
    """the pieces in one 3:2 picture, and the rect it covers: [west, north, east, south] in world yards"""
    img, (x0, y0) = join(pieces, True)
    w, h = img.size
    wide = max(w, h * 1.5) * 1.04
    size = (int(round(wide)), int(round(wide / 1.5)))
    left, top = (size[0] - w) // 2, (size[1] - h) // 2
    out = Image.new("RGBA", size, (0, 0, 0, 0))
    out.paste(img, (left, top))
    west, north = (x0 - left) / PX, (y0 - top) / PX
    return out, [round(v, 1) for v in (west, north, west + size[0] / PX, north + size[1] / PX)]


def join(pieces, corner=False):
    """[(array, right, down)] -> one picture: where pieces overlap, their middle value (the group's dots and the
    arrow walk about, the rooms don't); with corner, where its top left is too"""
    x0 = min(x - len(a) / 2 for a, x, _ in pieces)
    y0 = min(y - len(a) / 2 for a, _, y in pieces)
    w = int(max(x + len(a) / 2 for a, x, _ in pieces) - x0) + 2
    h = int(max(y + len(a) / 2 for a, _, y in pieces) - y0) + 2
    out = np.zeros((h, w, 4), np.uint8)
    put = [(a, int(round(x - len(a) / 2 - x0)), int(round(y - len(a) / 2 - y0))) for a, x, y in pieces]
    block = 128
    for top in range(0, h, block):
        for left in range(0, w, block):
            bh, bw = min(block, h - top), min(block, w - left)
            layers = []
            for a, i, j in put:
                n = len(a)
                if i >= left + bw or j >= top + bh or i + n <= left or j + n <= top:
                    continue
                y, x = np.mgrid[top:top + bh, left:left + bw]
                y, x = y - j, x - i
                d = np.hypot(x - (n - 1) / 2, y - (n - 1) / 2) / (n / 2)
                inside = (d < EDGE) & (x >= 0) & (y >= 0) & (x < n) & (y < n)
                if inside.any():
                    part = np.full((bh, bw, 3), np.nan, np.float32)
                    part[inside] = a[y[inside], x[inside]]
                    layers.append((part, d))
            if not layers:
                continue
            stack = np.stack([p for p, _ in layers])
            # (the arrow's spot only where no other piece has it)
            arrow = np.stack([d < ARROW for _, d in layers]) & ~np.isnan(stack[..., 0])
            others = (~np.isnan(stack[..., 0]) & ~arrow).any(0)
            stack[arrow & others] = np.nan
            seen = ~np.isnan(stack[..., 0]).all(0)
            tile = np.zeros((bh, bw, 4), np.float32)
            tile[seen, :3] = np.nanmedian(stack[:, seen], axis=0)
            tile[seen, 3] = 255
            out[top:top + bh, left:left + bw] = np.clip(tile, 0, 255).astype(np.uint8)
    img = Image.fromarray(out, "RGBA")
    return (img, (x0, y0)) if corner else img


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
    ap.add_argument("--no-log", action="store_true", help="join the shots by what they show alone")
    args = ap.parse_args()
    noted = [s for s in shots(args.wow) if (not args.map or s.get("instance") == args.map)
             and (not args.zone or s.get("zone") in args.zone)]
    if not noted:
        sys.exit("no shots noted: /cr mapshots in the game, walk through a dungeon, then /reload or log out")
    os.makedirs(args.out, exist_ok=True)
    if not args.no_log:
        ways, rest = trail(args.wow, noted), []
        for mid in sorted({int(s.get("instance") or 0) for s in noted}):
            mine = [s for s in noted if int(s.get("instance") or 0) == mid]
            pieces = placed(args.wow, mine, ways[mid]) if ways.get(mid) else []
            if not pieces:
                rest += mine
                continue
            img, rect = page(pieces)
            path = os.path.join(args.out, "%d.png" % mid)
            img.save(path)
            print("  %s: %s, %d shots, rect %s" % (path, mine[0].get("name") or "?", len(pieces), rect))
        noted = rest
    count = {}
    for mid, name, walk, pieces in walks(args.wow, noted):
        count[(mid, walk)] = n = count.get((mid, walk), 0) + 1
        path = os.path.join(args.out, "%d_%d_%d.png" % (mid, walk, n))
        join(pieces).save(path)
        print("  %s: %s, %d shots, %.1f pixels a yard" % (path, name, len(pieces), PX))


if __name__ == "__main__":
    main()
