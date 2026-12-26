#!/usr/bin/env python3
"""A map of a dungeon out of the player's own screenshots: Chain Reaction Companion's /cr mapshots has the
game take one every few steps, and notes where on the screen the minimap was. This cuts the minimap out of
each (nothing else of a screenshot is read into the map) and joins the pieces by what they show, for the
game tells an addon no position inside dungeons.

    python3 tools/stitch_minimap.py [--wow "E:/World of Warcraft/_forever_"] [--out cache/shots]
        [--map 2994] [--zone "Cell Block"] [--floor "Cell Block,Armory"] [--square] [--no-log]

Writes <map>_<walk>_<piece>.png, north up, and says how many yards a pixel is. The combat log does tell
where the player was, whenever they cast or were hit: with a log of the walk (Logs/*WoWCombatLog*.txt,
advanced logging on) every walk of a dungeon comes into one picture, <map>.png, 3:2, at its place in the
world, and its rect is printed for tools/own_maps.json. Rooms that lie over one another want a picture a
floor: --floor, the sub-zones of one (and the hour of a shot, 214113, that shows this floor from another's
sub-zone: on the stairs), again for the next: <map>_1.png, <map>_2.png. All the shots are placed together,
so the floors fit each other. --square: the minimap isn't round (EllesmereUI's, ElvUI's), its corners are
the map too. What lies over the minimap in every shot (the clock, the zone's name) is found and left out,
and so is the plain white the game draws where it has no picture (snow stays). The screenshots and the logs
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
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from PIL import Image, ImageFilter

PX = 2.0            # (pixels a yard on the map)
EDGE = 0.90         # (the part of the round minimap's radius used: its rim has the border and the buttons)
ARROW = 0.12        # (the middle of it is the player's arrow: left to the other pieces)
SQUARE = 0.97       # (the same of a square one's)
SURE = 6.0          # (a match has to stand out from the rest of the comparison this many times)
WORKERS = 4         # (pairs compared at a time: the game may be running beside it)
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
    d = middle(size)
    return (d < EDGE) & (d >= inner)


def middle(size):
    """how far from the middle each pixel is, 1 at the rim"""
    y, x = np.mgrid[:size, :size]
    return np.hypot(x - (size - 1) / 2, y - (size - 1) / 2) / (size / 2)


def grown(mask, by):
    """the mask, and what is up to so many pixels from it"""
    if by <= 0 or not mask.any():
        return mask
    return np.asarray(Image.fromarray(mask.astype(np.uint8) * 255).filter(ImageFilter.MaxFilter(2 * by + 1))) > 0


def face(cuts, square=False):
    """the part of the minimap that shows the map, in every one of the pieces of a size: not its rim, nor what
    lies over it in most of them (the clock, the zone's name and the dark strip under it)"""
    n = len(cuts[0])
    if square:
        y, x = np.mgrid[:n, :n]
        out = np.maximum(abs(x - (n - 1) / 2), abs(y - (n - 1) / 2)) / (n / 2) < SQUARE
    else:
        out = disc(n)
    if len(cuts) >= 12:
        grey = np.stack([a.min(-1) for a in cuts])
        rim = middle(n) > 0.6
        text = (grey > 170).mean(0) > 0.2
        never = np.stack([a.max(-1) for a in cuts]).max(0) < 45
        over = grown(text & rim, n // 40)
        # (the strip: what is never lit, right by the text)
        out &= ~(over | never & grown(over, n // 12))
    return out


def outline(img, shows=None):
    """what a piece shows, ready to be compared (offset): its outlines' spectrum, and the size it was made in"""
    g = img.mean(-1)
    # (room for a shift of seven tenths of a piece before it comes round again; a size the transform is quick at)
    n = next(v for v in (256, 320, 384, 512, 640, 768, 1024, 1280, 1536, 2048, 3072, 4096) if v >= 1.7 * len(g))
    whole = disc(len(g)) if shows is None else shows
    mask = whole & (middle(len(g)) >= ARROW)
    out = np.zeros((n, n), np.float32)
    # (what changes from spot to spot, not how bright it is: the light differs from one shot to the next)
    gy, gx = np.gradient(np.where(mask, g, g[mask].mean()))
    s = (n - len(g)) // 2
    inside = ~grown(~np.pad(mask, 3), 3)[3:-3, 3:-3]
    out[s:s + len(g), s:s + len(g)] = np.where(inside, np.hypot(gx, gy), 0)
    out[out > 0] -= out[out > 0].mean() if (out > 0).any() else 0
    return np.fft.rfft2(out).astype(np.complex64), n


def offset(a, b, far, about=(0, 0)):
    """how far right and down one piece's middle lies from another's, in pixels, by what both outlines show (the
    best match of all shifts up to far from the one it should be about); and how many times it stands out"""
    (fa, n), (fb, _) = a, b
    c = np.fft.fftshift(np.fft.irfft2(fa * np.conj(fb), s=(n, n)))
    # (only the square round where it may be)
    half = n // 2
    x0, x1 = max(0, int(half + about[0] - far)), min(n, int(half + about[0] + far) + 2)
    y0, y1 = max(0, int(half + about[1] - far)), min(n, int(half + about[1] + far) + 2)
    y, x = np.mgrid[y0:y1, x0:x1] - half
    near = np.hypot(x - about[0], y - about[1]) <= far
    if not near.any():
        return 0, 0, 0.0
    c = np.where(near, c[y0:y1, x0:x1], -np.inf)
    j, i = np.unravel_index(np.argmax(c), c.shape)
    fine = c[near]
    return int(i + x0 - half), int(j + y0 - half), float((c[j, i] - np.median(fine)) / (fine.std() + 1e-6))


STAMP = re.compile(r"(\d+)/(\d+)/(\d+) (\d+):(\d+):(\d+)\.(\d{3})")
MINE = re.compile(r'(Player-[0-9A-F-]+),"[^"]*",0x511,')
ZONE = re.compile(r'  ZONE_CHANGE,(\d+),"((?:[^"\\]|\\.)*)"')
PLACE = re.compile(r",(Player-[0-9A-F-]+),0{16},(?:-?[\d|]+,)+?(-?\d+\.\d\d),(-?\d+\.\d\d),-?\d+,-?\d+\.\d+,\d+")


def trail(wow, noted):
    """where the logs of those days say the player was in the shots' instances: {map: [(time, east, south)]}"""
    if not noted:
        return {}
    times = [datetime.datetime.strptime(s["at"], FORMAT) for s in noted]
    first, last = min(times), max(times)
    maps, out = {int(s.get("instance") or 0) for s in noted}, {}
    # (who comes back into an instance may be logged on the map outside, 1, under the instance's name)
    called = {s["name"]: int(s.get("instance") or 0) for s in noted if s.get("name")}
    for path in sorted(glob.glob(os.path.join(glob.escape(wow), "Logs", "**", "*WoWCombatLog*.txt"), recursive=True)):
        if datetime.datetime.fromtimestamp(os.path.getmtime(path)) < first:
            continue
        inside, me = None, None
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                m = "  ZONE_CHANGE," in line and ZONE.search(line)
                if m:
                    inside = int(m[1]) if int(m[1]) in maps else called.get(re.sub(r"\\(.)", r"\1", m[2]))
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


def placed(wow, noted, way, square=False):
    """the shots of one instance at their places in the world: [(array, right, down)], pixels from the map's
    middle, the part of each that shows the map, and their notes. Each is where the log has the player, moved
    to where it matches the shots round it; one the log has no place for is placed by its matches, or left out"""
    cuts = []
    for s in noted:
        path = picture(wow, s["at"])
        if path:
            cuts.append((s, cut(path, s), spot(way, s["at"])))
        else:
            print("  no screenshot of %s" % s["at"])
    n, joins, tried = len(cuts), {}, set()
    known = {i: cuts[i][2] for i in range(n) if cuts[i][2]}
    if not known:
        return [], None, []
    # (the minimap's zoom, or its size: pieces of different sizes, each with its own face)
    shows = {}
    for size in {len(a) for _, a, _ in cuts}:
        shows[size] = face([a for _, a, _ in cuts if len(a) == size], square)

    pool = ThreadPoolExecutor(WORKERS)
    lines = list(pool.map(lambda c: outline(c[1], shows[len(c[1])]), cuts))

    def match(asked):
        """[(one, other, far, about)] -> what each pair shows, or None"""
        def one(q):
            i, j, far, about = q
            if len(cuts[i][1]) != len(cuts[j][1]):
                return None
            dx, dy, sure = offset(lines[i], lines[j], far, about)
            # (rooms look alike, and on the stairs one shot shows this floor, the next another: not what the log
            # has the player elsewhere for)
            if i in known and j in known and math.dist((dx / PX, dy / PX), np.subtract(known[j], known[i])) > OFF:
                return None
            return (dx, dy, sure) if sure >= SURE else None
        return zip(asked, pool.map(one, asked))

    def groups():
        held = list(range(n))

        def root(i):
            while held[i] != i:
                i = held[i]
            return i

        for i, j in joins:
            held[root(i)] = root(j)
        return [root(i) for i in range(n)]

    def solve():
        """{shot: its place, in pixels}, of those joined to one the log knows"""
        roots = groups()
        good = {roots[i] for i in known}
        col = {i: k for k, i in enumerate(i for i in range(n) if roots[i] in good)}
        rows = [(i, None, [v * PX for v in p], 1 / 4.0) for i, p in known.items()]
        rows += [(i, j, at, 1.0) for (i, j), at in joins.items() if i in col]
        m, v = np.zeros((len(rows), len(col))), np.array([r[2] for r in rows], float)
        w = np.array([r[3] for r in rows])
        for r, (i, j, _, _) in enumerate(rows):
            if j is None:
                m[r, col[i]] = 1
            else:
                m[r, col[i]], m[r, col[j]] = -1, 1
        k = w
        # (a wrong match or a wrong place pulls the rest: what is far off counts less, a few times over)
        for _ in range(12):
            at = np.linalg.lstsq(m * k[:, None], v * k[:, None], rcond=None)[0]
            miss = np.hypot(*(m @ at - v).T) * w
            k = w / np.maximum(1, miss / 3)
        for r, (i, j, _, _) in enumerate(rows):
            if j is not None and miss[r] > 12 * PX:
                joins.pop((i, j), None)
        return {i: tuple(at[c]) for i, c in col.items()}

    # one shot and the next: as the crow flies no further than the player went
    ask = [(i, i + 1, (cuts[i + 1][0]["moved"] * 1.15 + 6) * PX, (0, 0)) for i in range(n - 1)
           if cuts[i + 1][0].get("moved") is not None and cuts[i + 1][0].get("walk") == cuts[i][0].get("walk")]
    for q, found in match(ask):
        if found:
            joins[q[:2]] = found[:2]
    for _ in range(4):
        at = solve()
        before = len(joins)
        # what lies near by now, about where it should
        ask = []
        for i in sorted(at):
            near = sorted((math.dist(at[i], at[j]), j) for j in at if j > i)
            for d, j in near[:10]:
                if (i, j) in joins or (i, j) in tried or d > len(cuts[i][1]) * 0.6:
                    continue
                tried.add((i, j))
                ask.append((i, j, OFF * PX, (at[j][0] - at[i][0], at[j][1] - at[i][1])))
        for q, found in match(ask):
            if found:
                joins[q[:2]] = found[:2]
        # a walk the log knows nothing of: where two of its shots, or one well enough, say the same of it
        roots, loose = groups(), {}
        for i in range(n):
            if i not in at:
                loose.setdefault(roots[i], []).append(i)
        for part in loose.values():
            votes = []
            ask = [(j, i, len(cuts[i][1]) * 0.6, (0, 0)) for i in part[:12] for j in at]
            for (j, i, _, _), found in match(ask):
                if found:
                    votes.append((found[2], j, i, found[:2], (at[j][0] + found[0], at[j][1] + found[1])))
            votes.sort(reverse=True)
            for sure, j, i, by, place in votes[:5]:
                same = [v for v in votes if v[2] == i and math.dist(v[4], place) <= 6 * PX]
                if len(same) >= 3 or len(same) == len(votes) and sure >= 2 * SURE:
                    for v in same:
                        joins[(v[1], v[2])] = v[3]
                    break
        if len(joins) == before:
            break
    at = solve()
    far = [math.dist(at[i], [v * PX for v in p]) / PX for i, p in known.items()]
    print("  %d shots, %d with a place in the log, %d matches; %d left out; a shot is %.1f yards from the log's place (median)"
          % (n, len(known), len(joins), n - len(at), float(np.median(far))))
    return [(cuts[i][1], at[i][0], at[i][1]) for i in sorted(at)], shows, [cuts[i][0] for i in sorted(at)]


def blank(low, pale):
    """where a picture is the plain white of no picture: flat white with an edge. Snow is as white in the light,
    but goes over into paler snow all round. low: each pixel's darkest colour; pale: where it may be such white"""
    flat, step = ~grown(low < 249, 2), 4
    (h0, w0), cells, near = low.shape, flat[::step, ::step], low[::step, ::step]
    h, w = cells.shape
    seen, out = np.zeros((h, w), bool), np.zeros((h, w), bool)
    for y, x in zip(*np.nonzero(cells)):
        if seen[y, x]:
            continue
        seen[y, x], todo, part = True, [(y, x)], []
        while todo:
            b, a = todo.pop()
            part.append((b, a))
            for j, i in ((b - 1, a), (b + 1, a), (b, a - 1), (b, a + 1)):
                if 0 <= j < h and 0 <= i < w and cells[j, i] and not seen[j, i]:
                    seen[j, i] = True
                    todo.append((j, i))
        ys, xs = np.array(part).T
        top, left = max(0, ys.min() - 3), max(0, xs.min() - 3)
        one = np.zeros((min(h, ys.max() + 4) - top, min(w, xs.max() + 4) - left), bool)
        one[ys - top, xs - left] = True
        by = near[top:top + one.shape[0], left:left + one.shape[1]][grown(one, 3) & ~grown(one, 1)]
        if (by < 180).mean() > 0.5:
            out[ys, xs] = True
    def whole(cells):
        return np.repeat(np.repeat(cells, step, 0), step, 1)[:h0, :w0]

    # (and the slivers of it a few yards off, behind a wall's line: too thin to be flat)
    white = flat & whole(grown(out, 1)) | pale & whole(grown(out, 6))
    while True:
        more = grown(white, 2) & pale | white
        if (more == white).all():
            return white
        white = more


def page(pieces, shows=None):
    """the pieces in one 3:2 picture, and the rect it covers: [west, north, east, south] in world yards. What
    the game has no picture of (plain white, and the black round the rooms) is left clear"""
    img, (x0, y0) = join(pieces, True, shows)
    a = np.array(img)
    low, high = a[..., :3].min(-1), a[..., :3].max(-1)
    white = blank(low, (low >= 236) & (high - low <= 8))
    # (to its edge. The black may have the red of a hurt player's screen)
    white = grown(white, 2) & (low >= 110) & (high - low <= 40) | white
    a[white | (high < 22) | (low < 8) & (high < 70)] = 0
    img = Image.fromarray(a, "RGBA")
    box = img.getbbox()
    if box:
        img, x0, y0 = img.crop(box), x0 + box[0], y0 + box[1]
    w, h = img.size
    wide = max(w, h * 1.5) * 1.04
    size = (int(round(wide)), int(round(wide / 1.5)))
    left, top = (size[0] - w) // 2, (size[1] - h) // 2
    out = Image.new("RGBA", size, (0, 0, 0, 0))
    out.paste(img, (left, top))
    west, north = (x0 - left) / PX, (y0 - top) / PX
    return out, [round(float(v), 1) for v in (west, north, west + size[0] / PX, north + size[1] / PX)]


def join(pieces, corner=False, shows=None):
    """[(array, right, down)] -> one picture: where pieces overlap, their middle value (the group's dots and the
    arrow walk about, the rooms don't); with corner, where its top left is too"""
    # (a loading screen's shot shows nothing; a hurt player's is red, and counts only where no other shows it)
    pieces = [p for p in pieces if (p[0].max(-1) > 45).mean() > 0.02] or pieces
    x0 = min(x - len(a) / 2 for a, x, _ in pieces)
    y0 = min(y - len(a) / 2 for a, _, y in pieces)
    w = int(max(x + len(a) / 2 for a, x, _ in pieces) - x0) + 2
    h = int(max(y + len(a) / 2 for a, _, y in pieces) - y0) + 2
    out = np.zeros((h, w, 4), np.uint8)
    put = [(a, int(round(x - len(a) / 2 - x0)), int(round(y - len(a) / 2 - y0)),
            bool(((a[..., 0] > 20) & (a[..., 1:].max(-1) < 12)).mean() > 0.1)) for a, x, y in pieces]
    whole = {len(a): disc(len(a)) for a, _, _ in pieces}
    block = 128
    for top in range(0, h, block):
        for left in range(0, w, block):
            bh, bw = min(block, h - top), min(block, w - left)
            layers = []
            for a, i, j, red in put:
                n = len(a)
                if i >= left + bw or j >= top + bh or i + n <= left or j + n <= top:
                    continue
                y, x = np.mgrid[top:top + bh, left:left + bw]
                y, x = y - j, x - i
                d = np.hypot(x - (n - 1) / 2, y - (n - 1) / 2) / (n / 2)
                inside = (x >= 0) & (y >= 0) & (x < n) & (y < n)
                inside[inside] = (shows or {}).get(n, whole[n])[y[inside], x[inside]]
                if inside.any():
                    part = np.full((bh, bw, 3), np.nan, np.float32)
                    part[inside] = a[y[inside], x[inside]]
                    layers.append((part, np.zeros_like(d) if red else d))
            if not layers:
                continue
            stack = np.stack([p for p, _ in layers])
            # (the arrow's spot, and a red shot, only where no other piece has it)
            arrow = np.stack([d < ARROW for _, d in layers]) & ~np.isnan(stack[..., 0])
            others = (~np.isnan(stack[..., 0]) & ~arrow).any(0)
            stack[arrow & others] = np.nan
            # (from far off the game doesn't draw every room: black loses to a room a few of the shots show)
            dark = stack.max(-1) < 22
            rooms, shots_here = (stack.max(-1) >= 22).sum(0), (~np.isnan(stack[..., 0])).sum(0)
            stack[dark & (rooms >= 2) & (rooms * 5 >= shots_here)] = np.nan
            seen = ~np.isnan(stack[..., 0]).all(0)
            tile = np.zeros((bh, bw, 4), np.float32)
            tile[seen, :3] = np.nanmedian(stack[:, seen], axis=0)
            tile[seen, 3] = 255
            out[top:top + bh, left:left + bw] = np.clip(tile, 0, 255).astype(np.uint8)
    img = Image.fromarray(out, "RGBA")
    return (img, (x0, y0)) if corner else img


def floors(pieces, who, asked):
    """[(the end of its file's name, its pieces)] of each floor asked for (--floor), or all in one"""
    if not asked:
        return [("", pieces)]
    lists = [[v.strip() for v in one.split(",") if v.strip()] for one in asked]
    out, none = [[] for _ in lists], {}
    for piece, s in zip(pieces, who):
        hour, zone = s["at"][-6:], s.get("zone") or "?"
        i = next((i for key in (hour, zone) for i, one in enumerate(lists) if key in one), None)
        if i is None:
            none[zone] = none.get(zone, 0) + 1
        else:
            out[i].append(piece)
    for zone, n in sorted(none.items()):
        print("  on no floor: %s, %d shots" % (zone, n))
    return [("_%d" % i, some) for i, some in enumerate(out, 1) if some]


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
            dx, dy, sure = offset(outline(last[1]), outline(a), (s["moved"] * 1.15 + 6) * PX)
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
    ap.add_argument("--floor", action="append", help="a floor's sub-zones and shots (their hour), with commas: a picture of its own (again: the next)")
    ap.add_argument("--square", action="store_true", help="the minimap is square: its corners are the map too")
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
            pieces, shows, who = placed(args.wow, mine, ways[mid], args.square) if ways.get(mid) else ([], None, [])
            if not pieces:
                rest += mine
                continue
            for name, some in floors(pieces, who, args.floor):
                img, rect = page(some, shows)
                path = os.path.join(args.out, "%d%s.png" % (mid, name))
                img.save(path)
                print("  %s: %s, %d shots, rect %s" % (path, mine[0].get("name") or "?", len(some), rect))
        noted = rest
    count = {}
    for mid, name, walk, pieces in walks(args.wow, noted):
        count[(mid, walk)] = n = count.get((mid, walk), 0) + 1
        path = os.path.join(args.out, "%d_%d_%d.png" % (mid, walk, n))
        join(pieces).save(path)
        print("  %s: %s, %d shots, %.1f pixels a yard" % (path, name, len(pieces), PX))


if __name__ == "__main__":
    main()
