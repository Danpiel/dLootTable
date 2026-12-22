#!/usr/bin/env python3
"""Pictures of the dungeons' floors for the Map tab, in the addon's own folder (Media/Maps).

WoW Forever's client has no dungeon maps of its own (its UiMap table holds zones and battlegrounds
only), and it draws Blizzard's floor pictures from the classic clients, by their file IDs, as a
green square. So each floor's 4 x 3 tiles of 256 (Data/Maps.lua, OpenMap's data) are fetched from
wago.tools (the game's files, build sources.BUILD), joined into the 1002 x 668 picture, made
768 x 512 (the same 3:2) and written as one 1024 x 512 BLP (DXT1, no mipmaps; the picture in its
left 768 px, the last column repeated past it so the edge doesn't take in black).

Blizzard's art: these pictures are Blizzard Entertainment's (NOTICE.md).

    uv run --with numpy --with pillow python3 tools/build_maps.py [--cache cache]

Then tools/build_data.py, which marks the floors that have a picture here (art = "<map>_<floor>").
Tiles are kept in <cache>/maptiles; a picture already made is made again only with --force.
"""

import argparse
import os
import re
import struct
import sys
import time
import urllib.error
import urllib.request

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from sources import BUILD  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MAPS_LUA = os.path.join(ROOT, "Data", "Maps.lua")
OUT = os.path.join(ROOT, "Media", "Maps")
PIC_W, PIC_H = 1002, 668
ART_W, ART_H = 768, 512
TEX_W, TEX_H = 1024, 512
URL = "https://wago.tools/api/casc/%d?download&version=%s"


def floors_of_maps_lua():
    """[(map, floor index, [12 tile file IDs])] for the floors Data/Maps.lua has Blizzard's pictures of"""
    text = open(MAPS_LUA, encoding="utf-8").read()
    section = text[text.index("ns.DungeonMaps = {"):text.index("ns.BossPlaces = {")]
    out = []
    for m in re.finditer(r"^\t\[(\d+)\] = \{\n(.*?)^\t\},", section, re.S | re.M):
        for i, f in enumerate(re.finditer(r"^\t\t\{(.*)\},$", m.group(2), re.M), 1):
            if "openmap = true" in f.group(1):
                continue
            tiles = re.search(r"tiles = \{ ([\d, ]+) \}", f.group(1))
            if tiles:
                out.append((int(m.group(1)), i, [int(t) for t in tiles.group(1).split(",")]))
    return out


def fetch(fdid, folder):
    path = os.path.join(folder, "%d.blp" % fdid)
    if not os.path.exists(path):
        req = urllib.request.Request(URL % (fdid, BUILD), headers={"User-Agent": "dLootTable data build"})
        for attempt in range(8):
            try:
                with urllib.request.urlopen(req, timeout=60) as r:
                    data = r.read()
                break
            except urllib.error.HTTPError as e:
                # (wago.tools limits how often it's asked: wait as long as it says, else longer each time)
                if e.code != 429 or attempt == 7:
                    raise
                wait = e.headers.get("Retry-After")
                time.sleep(float(wait) if wait and wait.isdigit() else 5 * (attempt + 1))
        if data[:4] != b"BLP2":
            raise SystemExit("file %d: not a BLP (%r)" % (fdid, data[:60]))
        with open(path + ".part", "wb") as f:
            f.write(data)
        os.replace(path + ".part", path)
        time.sleep(0.5)
    return open(path, "rb").read()


# ---------------------------------------------------------------------------
# BLP
# ---------------------------------------------------------------------------

def rgb565(c):
    c = c.astype(np.uint32)
    r, g, b = (c >> 11) & 31, (c >> 5) & 63, c & 31
    return np.stack([(r << 3) | (r >> 2), (g << 2) | (g >> 4), (b << 3) | (b >> 2)], -1).astype(np.float32)


def decode_dxt(data, w, h, block):
    """DXT1 (block 8), DXT3 / DXT5 (block 16: the colour half; alpha dropped) -> h x w x 3 uint8"""
    bw, bh = max(1, w // 4), max(1, h // 4)
    raw = np.frombuffer(data[:bw * bh * block], np.uint8).reshape(bh * bw, block)
    col = raw[:, block - 8:]
    c0 = col[:, 0].astype(np.uint16) | (col[:, 1].astype(np.uint16) << 8)
    c1 = col[:, 2].astype(np.uint16) | (col[:, 3].astype(np.uint16) << 8)
    idx = col[:, 4:8].copy().view("<u4").reshape(-1)
    e0, e1 = rgb565(c0), rgb565(c1)
    four = (c0 > c1)[:, None] | (block == 16)
    p2 = np.where(four, (2 * e0 + e1) / 3, (e0 + e1) / 2)
    p3 = np.where(four, (e0 + 2 * e1) / 3, 0)
    pal = np.stack([e0, e1, p2, p3], 1)  # blocks x 4 x 3
    sel = (idx[:, None] >> (2 * np.arange(16, dtype=np.uint32))) & 3  # blocks x 16
    px = np.take_along_axis(pal, sel[:, :, None].astype(np.int64).repeat(3, 2), 1)  # blocks x 16 x 3
    img = px.reshape(bh, bw, 4, 4, 3).transpose(0, 2, 1, 3, 4).reshape(bh * 4, bw * 4, 3)
    return np.clip(np.rint(img), 0, 255).astype(np.uint8)[:h, :w]


def read_blp(data):
    if data[:4] != b"BLP2":
        raise ValueError("not BLP2")
    _, comp, adepth, atype, _ = struct.unpack_from("<IBBBB", data, 4)
    w, h = struct.unpack_from("<II", data, 12)
    offset = struct.unpack_from("<16I", data, 20)[0]
    size = struct.unpack_from("<16I", data, 84)[0]
    body = data[offset:offset + size]
    if comp == 2:
        block = 8 if atype == 0 and adepth <= 1 else 16
        return decode_dxt(body, w, h, block)
    if comp == 1:
        pal = np.frombuffer(data[148:148 + 1024], np.uint8).reshape(256, 4)[:, [2, 1, 0]]
        return pal[np.frombuffer(body[:w * h], np.uint8)].reshape(h, w, 3)
    if comp == 3:
        return np.frombuffer(body[:w * h * 4], np.uint8).reshape(h, w, 4)[:, :, [2, 1, 0]].copy()
    raise ValueError("BLP compression %d" % comp)


def encode_dxt1(img):
    """h x w x 3 uint8 (both multiples of 4) -> DXT1 blocks: endpoints along each block's main
    colour axis, each pixel the nearest of the four colours"""
    h, w, _ = img.shape
    px = img.reshape(h // 4, 4, w // 4, 4, 3).transpose(0, 2, 1, 3, 4).reshape(-1, 16, 3).astype(np.float32)
    mean = px.mean(1, keepdims=True)
    d = px - mean
    cov = np.einsum("bij,bik->bjk", d, d)
    axis = np.ones((px.shape[0], 3), np.float32)
    for _ in range(8):
        axis = np.einsum("bjk,bk->bj", cov, axis)
        n = np.linalg.norm(axis, axis=1, keepdims=True)
        axis = np.where(n > 1e-6, axis / np.maximum(n, 1e-6), np.float32(0.57735))
    t = np.einsum("bij,bj->bi", d, axis)
    lo = mean[:, 0] + axis * t.min(1, keepdims=True)
    hi = mean[:, 0] + axis * t.max(1, keepdims=True)

    def q565(c):
        c = np.clip(np.rint(c), 0, 255).astype(np.uint32)
        return ((c[:, 0] * 31 + 127) // 255 << 11) | ((c[:, 1] * 63 + 127) // 255 << 5) | ((c[:, 2] * 31 + 127) // 255)

    a, b = q565(hi), q565(lo)
    swap = a < b
    a, b = np.where(swap, b, a), np.where(swap, a, b)
    e0, e1 = rgb565(a.astype(np.uint16)), rgb565(b.astype(np.uint16))
    pal = np.stack([e0, e1, (2 * e0 + e1) / 3, (e0 + 2 * e1) / 3], 1)  # blocks x 4 x 3
    dist = ((px[:, :, None, :] - pal[:, None, :, :]) ** 2).sum(-1)  # blocks x 16 x 4
    sel = dist.argmin(2).astype(np.uint32)
    sel[a == b] = 0  # (one colour: c0 == c1 would read index 3 as black)
    idx = (sel << (2 * np.arange(16, dtype=np.uint32))).sum(1).astype(np.uint32)
    out = np.zeros((px.shape[0], 8), np.uint8)
    out[:, 0:2] = a.astype("<u2").view(np.uint8).reshape(-1, 2)
    out[:, 2:4] = b.astype("<u2").view(np.uint8).reshape(-1, 2)
    out[:, 4:8] = idx.astype("<u4").view(np.uint8).reshape(-1, 4)
    return out.tobytes()


def write_blp_dxt1(path, img):
    h, w, _ = img.shape
    data = encode_dxt1(img)
    head = b"BLP2" + struct.pack("<IBBBB", 1, 2, 0, 0, 0) + struct.pack("<II", w, h)
    offsets = [1172] + [0] * 15
    sizes = [len(data)] + [0] * 15
    head += struct.pack("<16I", *offsets) + struct.pack("<16I", *sizes) + bytes(1024)
    assert len(head) == 1172
    with open(path + ".part", "wb") as f:
        f.write(head + data)
    os.replace(path + ".part", path)


# ---------------------------------------------------------------------------

def floor_picture(tiles, folder):
    full = np.zeros((768, 1024, 3), np.uint8)
    for k, fdid in enumerate(tiles):
        tile = read_blp(fetch(fdid, folder))
        if tile.shape[:2] != (256, 256):
            tile = np.asarray(Image.fromarray(tile).resize((256, 256), Image.LANCZOS))
        r, c = divmod(k, 4)
        full[r * 256:(r + 1) * 256, c * 256:(c + 1) * 256] = tile
    pic = Image.fromarray(full[:PIC_H, :PIC_W]).resize((ART_W, ART_H), Image.LANCZOS)
    tex = np.zeros((TEX_H, TEX_W, 3), np.uint8)
    tex[:, :ART_W] = np.asarray(pic)
    tex[:, ART_W:] = tex[:, ART_W - 1:ART_W]
    return tex


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--cache", default="cache")
    ap.add_argument("--force", action="store_true", help="make every picture again")
    args = ap.parse_args()
    folder = os.path.join(args.cache, "maptiles")
    os.makedirs(folder, exist_ok=True)
    os.makedirs(OUT, exist_ok=True)
    floors = floors_of_maps_lua()
    wanted = set()
    made = 0
    for mid, index, tiles in floors:
        name = "%d_%d" % (mid, index)
        wanted.add(name + ".blp")
        path = os.path.join(OUT, name + ".blp")
        if os.path.exists(path) and not args.force:
            continue
        write_blp_dxt1(path, floor_picture(tiles, folder))
        made += 1
        print("  %s" % name, flush=True)
    stale = [f for f in os.listdir(OUT) if f.endswith(".blp") and f not in wanted
             and not f.startswith("own_")]     # (tools/build_own_maps.py makes those)
    for f in stale:
        os.remove(os.path.join(OUT, f))
    size = sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT))
    print("floors %d, made %d, removed %d, Media/Maps %.1f MB" % (len(floors), made, len(stale), size / 1e6))


if __name__ == "__main__":
    main()
