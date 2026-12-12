"""Draws dLootTable's icon in the manner of the game's own: an open treasure chest, gold heaped in
it and an epic gem on top, lit by its own glow against a torch-lit dungeon wall. Drawn from
shapes and gradients here, nothing taken from the game's art.

Writes the two files the repository keeps:
    .github/logo.png   400x400, in a gold bevelled frame (CurseForge, GitHub)
    Media/Icon.tga     128x128, the art with a dark bevelled edge as the game's icons have (the
                       toc's IconTexture, the minimap button); uncompressed 32-bit TGA
Run from the repository root with Pillow installed:
    python3 tools/make_logo.py
"""

import os
import random
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = sys.argv[1] if len(sys.argv) > 1 else "."
S = 1024  # drawing size; scaled down at the end for smooth edges

INK = (26, 14, 8, 255)


def P(x, y):
    return (x * S, y * S)


def B(x0, y0, x1, y1):
    return [x0 * S, y0 * S, x1 * S, y1 * S]


def solid(color, size=(S, S)):
    return Image.new("RGBA", size, color)


def vgrad(top, bottom, y0=0.0, y1=1.0):
    """A full-size image going from `top` at y0 to `bottom` at y1 (flat beyond them)."""
    ramp = Image.linear_gradient("L").resize((1, max(1, int((y1 - y0) * S))))
    mask = Image.new("L", (1, S), 0)
    mask.paste(255, (0, int(y1 * S), 1, S))
    mask.paste(ramp, (0, int(y0 * S)))
    return Image.composite(solid(bottom), solid(top), mask.resize((S, S)))


def hgrad(left, right, x0=0.0, x1=1.0):
    return vgrad(left, right, x0, x1).transpose(Image.Transpose.TRANSPOSE)


def radial(inner, outer, cx, cy, r):
    """`inner` at (cx, cy) fading to `outer` at radius r and beyond."""
    size = max(2, int(2 * r * S))
    ring = Image.radial_gradient("L").resize((size, size))
    mask = Image.new("L", (S, S), 255)
    mask.paste(ring, (int((cx - r) * S), int((cy - r) * S)))
    return Image.composite(solid(outer), solid(inner), mask)


def shape(draw_fn):
    """A mask drawn by draw_fn(ImageDraw)."""
    mask = Image.new("L", (S, S), 0)
    draw_fn(ImageDraw.Draw(mask))
    return mask


def put(image, fill, mask, alpha=1.0):
    if alpha < 1.0:
        mask = mask.point(lambda v: int(v * alpha))
    image.alpha_composite(Image.composite(fill, solid((0, 0, 0, 0)), mask))


def texture(image, strength, seed, blur=1.2):
    """Soft-light noise over the image: the grain of a painted icon."""
    rnd = random.Random(seed)
    n = S // 2
    noise = Image.frombytes("L", (n, n), bytes(rnd.randrange(256) for _ in range(n * n)))
    noise = noise.resize((S, S), Image.BICUBIC).filter(ImageFilter.GaussianBlur(blur))
    noise = noise.point(lambda v: int(128 + (v - 128) * strength))
    rgb = image.convert("RGB")
    lit = ImageChops.soft_light(rgb, Image.merge("RGB", (noise, noise, noise)))
    out = lit.convert("RGBA")
    out.putalpha(image.getchannel("A"))
    return out


def outline(image, mask, width, color=INK):
    grown = mask.filter(ImageFilter.MaxFilter(width | 1))
    put(image, solid(color), ImageChops.subtract(grown, mask))


# ----------------------------------------------------------------------------------------------
# The wall behind
# ----------------------------------------------------------------------------------------------

def wall():
    image = radial((176, 96, 36, 255), (18, 9, 6, 255), 0.5, 0.42, 0.78)
    rnd = random.Random(3)
    # stone blocks, each a little darker or lighter, the mortar between them dark
    rows, height = 9, 1 / 8
    blocks = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    bd = ImageDraw.Draw(blocks)
    for row in range(rows):
        y = row * height - 0.02
        offset = 0.0 if row % 2 == 0 else 0.15
        x = -offset
        while x < 1.0:
            w = rnd.uniform(0.24, 0.34)
            shade = rnd.randint(0, 70)
            bd.rectangle(B(x + 0.006, y + 0.006, x + w - 0.006, y + height - 0.006), fill=(0, 0, 0, shade))
            # a lit top edge on each block
            bd.line([P(x + 0.01, y + 0.01), P(x + w - 0.01, y + 0.01)], fill=(255, 200, 140, 26), width=int(S * 0.006))
            bd.rectangle(B(x, y, x + w, y + 0.006), fill=(10, 5, 3, 150))
            bd.rectangle(B(x, y, x + 0.006, y + height), fill=(10, 5, 3, 150))
            x += w
    blocks = blocks.filter(ImageFilter.GaussianBlur(S * 0.003))
    image.alpha_composite(blocks)
    return texture(image, 0.55, 11, 2.0)


def glow(image):
    # rays fanning up out of the chest, and the warm light round its gold
    rays = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    rd = ImageDraw.Draw(rays)
    ox, oy = 0.5, 0.5
    for i, (a, b) in enumerate([(-0.62, -0.52), (-0.40, -0.31), (-0.17, -0.08), (0.04, 0.13), (0.26, 0.35), (0.49, 0.58)]):
        alpha = 96 if i % 2 == 0 else 64
        rd.polygon([P(ox, oy), P(ox + a, -0.05), P(ox + b, -0.05)], fill=(255, 214, 120, alpha))
    rays = rays.filter(ImageFilter.GaussianBlur(S * 0.018))
    image.alpha_composite(rays)
    halo = radial((255, 200, 90, 255), (255, 200, 90, 255), 0.5, 0.46, 0.36)
    halo_mask = shape(lambda d: d.ellipse(B(0.14, 0.12, 0.86, 0.80), fill=255)).filter(ImageFilter.GaussianBlur(S * 0.09))
    put(image, halo, halo_mask, 0.8)


# ----------------------------------------------------------------------------------------------
# The chest
# ----------------------------------------------------------------------------------------------

GOLD_HI = (255, 222, 112, 255)
GOLD = (226, 170, 58, 255)
GOLD_LO = (112, 60, 10, 255)


def gold_fill(y0, y1):
    return vgrad(GOLD_HI, GOLD_LO, y0, y1)


def lid(image):
    # open and leaning back: its inside shows, lit from below by the gold
    def lid_shape(d):
        d.polygon([P(0.22, 0.50), P(0.78, 0.50), P(0.75, 0.26), P(0.25, 0.26)], fill=255)
        d.chord(B(0.25, 0.13, 0.75, 0.39), 180, 360, fill=255)
    mask = shape(lid_shape)
    inner = vgrad((44, 22, 10, 255), (168, 96, 40, 255), 0.14, 0.50)
    put(image, inner, mask)
    # planks of the inside
    planks = shape(lambda d: [d.line([P(0.24, y), P(0.76, y)], fill=255, width=int(S * 0.008)) for y in (0.30, 0.38, 0.45)])
    put(image, solid((30, 14, 6, 255)), ImageChops.multiply(planks, mask), 0.7)
    # its gold rim
    rim = Image.new("L", (S, S), 0)
    rd = ImageDraw.Draw(rim)
    w = int(S * 0.034)
    rd.arc(B(0.25, 0.13, 0.75, 0.39), 180, 360, fill=255, width=w)
    rd.line([P(0.234, 0.26), P(0.213, 0.50)], fill=255, width=w)
    rd.line([P(0.766, 0.26), P(0.787, 0.50)], fill=255, width=w)
    put(image, gold_fill(0.13, 0.50), rim)
    outline(image, ImageChops.lighter(mask, rim), int(S * 0.012))


def coins(image):
    rnd = random.Random(5)
    # the heap, rising out of the chest and spilling over its front
    def heap(d):
        d.ellipse(B(0.20, 0.36, 0.80, 0.66), fill=255)
        d.polygon([P(0.20, 0.52), P(0.80, 0.52), P(0.80, 0.60), P(0.20, 0.60)], fill=255)
    mask = shape(heap)
    put(image, vgrad((255, 226, 120, 255), (150, 92, 20, 255), 0.36, 0.60), mask)
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    spots = []
    for _ in range(140):
        x = rnd.uniform(0.22, 0.78)
        y = rnd.uniform(0.38, 0.58)
        # inside the heap's dome
        if ((x - 0.5) / 0.30) ** 2 + ((y - 0.51) / 0.15) ** 2 <= 1.0:
            spots.append((y, x))
    for y, x in sorted(spots):
        r = rnd.uniform(0.022, 0.032)
        tone = 0.65 + 0.35 * (1 - (y - 0.38) / 0.20)
        face = tuple(int(c * tone) for c in (250, 200, 80)) + (255,)
        ld.ellipse(B(x - r, y - r * 0.55, x + r, y + r * 0.55), fill=(110, 64, 12, 255))
        ld.ellipse(B(x - r * 0.86, y - r * 0.55, x + r * 0.86, y + r * 0.38), fill=face)
        ld.arc(B(x - r * 0.7, y - r * 0.45, x + r * 0.7, y + r * 0.25), 200, 320, fill=(255, 245, 190, 255), width=max(1, int(S * 0.004)))
    image.alpha_composite(Image.composite(layer, solid((0, 0, 0, 0)), mask))
    outline(image, mask, int(S * 0.010), (70, 38, 8, 255))


def spilled(image):
    # a few coins on the floor before the chest
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    for x, y, r in [(0.14, 0.90, 0.034), (0.21, 0.925, 0.03), (0.83, 0.905, 0.034), (0.88, 0.93, 0.028), (0.76, 0.935, 0.026)]:
        ld.ellipse(B(x - r, y - r * 0.5, x + r, y + r * 0.62), fill=(90, 50, 10, 255))
        ld.ellipse(B(x - r * 0.9, y - r * 0.5, x + r * 0.9, y + r * 0.42), fill=(240, 186, 70, 255))
        ld.arc(B(x - r * 0.7, y - r * 0.4, x + r * 0.7, y + r * 0.3), 200, 320, fill=(255, 245, 190, 255), width=max(1, int(S * 0.004)))
    image.alpha_composite(layer)


def body(image):
    shadow = shape(lambda d: d.ellipse(B(0.10, 0.82, 0.90, 0.98), fill=255)).filter(ImageFilter.GaussianBlur(S * 0.02))
    put(image, solid((0, 0, 0, 255)), shadow, 0.75)
    front = shape(lambda d: d.rectangle(B(0.18, 0.56, 0.82, 0.88), fill=255))
    wood = vgrad((150, 86, 40, 255), (62, 32, 14, 255), 0.56, 0.88)
    # lit from the upper left
    wood = Image.blend(wood, hgrad((170, 104, 54, 255), (40, 20, 8, 255)), 0.28)
    rnd = random.Random(9)
    grain = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(grain)
    for _ in range(70):
        y = rnd.uniform(0.57, 0.87)
        x = rnd.uniform(0.15, 0.7)
        gd.line([P(x, y), P(x + rnd.uniform(0.08, 0.25), y + rnd.uniform(-0.004, 0.004))], fill=(30, 14, 4, rnd.randint(50, 120)), width=max(1, int(S * 0.003)))
    wood.alpha_composite(grain)
    put(image, texture(wood, 0.8, 13, 0.8), front)
    seams = shape(lambda d: [d.line([P(0.18, y), P(0.82, y)], fill=255, width=int(S * 0.009)) for y in (0.665, 0.77)])
    put(image, solid((24, 10, 4, 255)), seams, 0.9)
    # gold bands: along the top and the bottom, and two down the front
    bands = shape(lambda d: (
        d.rectangle(B(0.17, 0.545, 0.83, 0.595), fill=255),
        d.rectangle(B(0.17, 0.845, 0.83, 0.885), fill=255),
        d.rectangle(B(0.255, 0.545, 0.315, 0.885), fill=255),
        d.rectangle(B(0.685, 0.545, 0.745, 0.885), fill=255),
    ))
    put(image, gold_fill(0.54, 0.89), bands)
    lit = shape(lambda d: (
        d.line([P(0.17, 0.55), P(0.83, 0.55)], fill=255, width=int(S * 0.008)),
        d.line([P(0.26, 0.60), P(0.26, 0.84)], fill=255, width=int(S * 0.008)),
        d.line([P(0.69, 0.60), P(0.69, 0.84)], fill=255, width=int(S * 0.008)),
    ))
    put(image, solid((255, 240, 170, 255)), lit, 0.6)
    outline(image, ImageChops.lighter(front, bands), int(S * 0.012))
    # rivets
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    for x in (0.285, 0.715):
        for y in (0.57, 0.72, 0.865):
            r = 0.014
            ld.ellipse(B(x - r, y - r, x + r, y + r), fill=(70, 40, 10, 255))
            ld.ellipse(B(x - r * 0.75, y - r * 0.85, x + r * 0.6, y + r * 0.5), fill=(255, 232, 150, 255))
    image.alpha_composite(layer)
    # the lock plate and its keyhole
    def plate(d):
        d.polygon([P(0.43, 0.585), P(0.57, 0.585), P(0.57, 0.68), P(0.50, 0.735), P(0.43, 0.68)], fill=255)
    pm = shape(plate)
    put(image, gold_fill(0.585, 0.735), pm)
    outline(image, pm, int(S * 0.010))
    hole = shape(lambda d: (d.ellipse(B(0.485, 0.62, 0.515, 0.65), fill=255),
                            d.polygon([P(0.492, 0.64), P(0.508, 0.64), P(0.514, 0.69), P(0.486, 0.69)], fill=255)))
    put(image, solid((18, 8, 2, 255)), hole)


def gem(image):
    # an epic gem on the gold, cut: a table, crown facets and a point
    cx, cy = 0.50, 0.385
    top = [P(cx - 0.075, cy - 0.04), P(cx + 0.075, cy - 0.04)]
    left, right = P(cx - 0.115, cy + 0.01), P(cx + 0.115, cy + 0.01)
    point = P(cx, cy + 0.13)
    mid_l, mid_r = P(cx - 0.045, cy + 0.01), P(cx + 0.045, cy + 0.01)
    facets = [
        ([top[0], top[1], mid_r, mid_l], (226, 150, 255, 255)),     # the table
        ([top[0], mid_l, left], (196, 104, 250, 255)),
        ([top[1], right, mid_r], (122, 36, 186, 255)),
        ([left, mid_l, point], (150, 60, 214, 255)),
        ([mid_l, mid_r, point], (176, 82, 236, 255)),
        ([mid_r, right, point], (84, 20, 140, 255)),
    ]
    whole = shape(lambda d: d.polygon([top[0], top[1], right, point, left], fill=255))
    glow_mask = whole.filter(ImageFilter.MaxFilter(int(S * 0.04) | 1)).filter(ImageFilter.GaussianBlur(S * 0.02))
    put(image, solid((220, 140, 255, 255)), glow_mask, 0.55)
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    for points, color in facets:
        ld.polygon(points, fill=color)
    image.alpha_composite(layer)
    outline(image, whole, int(S * 0.010), (40, 8, 60, 255))
    # the sparkle
    sx, sy = cx - 0.05, cy - 0.04
    star = shape(lambda d: (d.polygon([P(sx, sy - 0.07), P(sx + 0.012, sy), P(sx, sy + 0.07), P(sx - 0.012, sy)], fill=255),
                            d.polygon([P(sx - 0.07, sy), P(sx, sy - 0.012), P(sx + 0.07, sy), P(sx, sy + 0.012)], fill=255)))
    put(image, solid((255, 255, 255, 255)), star.filter(ImageFilter.GaussianBlur(S * 0.002)))
    put(image, solid((255, 255, 255, 255)), shape(lambda d: d.ellipse(B(sx - 0.016, sy - 0.016, sx + 0.016, sy + 0.016), fill=255)).filter(ImageFilter.GaussianBlur(S * 0.006)))


# ----------------------------------------------------------------------------------------------
# Edges
# ----------------------------------------------------------------------------------------------

def vignette(image):
    dark = radial((0, 0, 0, 0), (0, 0, 0, 255), 0.5, 0.48, 0.80)
    image.alpha_composite(Image.blend(solid((0, 0, 0, 0)), dark, 0.75))


def icon_edge(image):
    """The game's icons: a dark edge, lit inside along the top and left, shaded along the others."""
    e = 0.028
    d = ImageDraw.Draw(image)
    lit = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ld = ImageDraw.Draw(lit)
    w = int(S * 0.016)
    ld.line([P(e, e + 0.008), P(1 - e, e + 0.008)], fill=(255, 230, 180, 70), width=w)
    ld.line([P(e + 0.008, e), P(e + 0.008, 1 - e)], fill=(255, 230, 180, 50), width=w)
    ld.line([P(e, 1 - e - 0.008), P(1 - e, 1 - e - 0.008)], fill=(0, 0, 0, 120), width=w)
    ld.line([P(1 - e - 0.008, e), P(1 - e - 0.008, 1 - e)], fill=(0, 0, 0, 110), width=w)
    image.alpha_composite(lit.filter(ImageFilter.GaussianBlur(S * 0.004)))
    edge = int(e * S)
    for i in range(edge):
        a = int(255 * (1 - i / edge) ** 0.6)
        d.rectangle([i, i, S - 1 - i, S - 1 - i], outline=(8, 4, 2, a))


def art():
    image = wall()
    glow(image)
    lid(image)
    coins(image)
    body(image)
    spilled(image)
    gem(image)
    vignette(image)
    return image


def gold_frame(inner):
    """The art in a gold frame, bevelled: lit along its top and left, in shadow along the others."""
    f = 0.075
    image = solid(INK)
    bevel = [
        ([P(0, 0), P(1, 0), P(1 - f, f), P(f, f)], vgrad((255, 236, 160, 255), (196, 140, 46, 255), 0, f)),
        ([P(0, 0), P(f, f), P(f, 1 - f), P(0, 1)], hgrad((250, 222, 140, 255), (186, 128, 40, 255), 0, f)),
        ([P(0, 1), P(f, 1 - f), P(1 - f, 1 - f), P(1, 1)], vgrad((150, 96, 26, 255), (84, 48, 10, 255), 1 - f, 1)),
        ([P(1, 0), P(1, 1), P(1 - f, 1 - f), P(1 - f, f)], hgrad((140, 88, 22, 255), (90, 52, 12, 255), 1 - f, 1)),
    ]
    for points, fill in bevel:
        put(image, fill, shape(lambda d, p=points: d.polygon(p, fill=255)))
    image = texture(image, 0.35, 17, 1.0)
    d = ImageDraw.Draw(image)
    for t, color in [(0.004, INK), (f * 0.5, (255, 240, 190, 90)), (f - 0.006, INK)]:
        d.rectangle(B(t, t, 1 - t, 1 - t), outline=color, width=max(2, int(S * 0.006)))
    size = int((1 - 2 * f) * S)
    image.paste(inner.resize((size, size), Image.LANCZOS), (int(f * S), int(f * S)))
    d = ImageDraw.Draw(image)
    d.rectangle(B(f, f, 1 - f, 1 - f), outline=INK, width=max(2, int(S * 0.008)))
    # a gem set in each corner
    for cx, cy in [(f / 2, f / 2), (1 - f / 2, f / 2), (f / 2, 1 - f / 2), (1 - f / 2, 1 - f / 2)]:
        r = f * 0.34
        d.polygon([P(cx, cy - r), P(cx + r, cy), P(cx, cy + r), P(cx - r, cy)], fill=(150, 60, 214, 255), outline=INK)
        d.polygon([P(cx, cy - r), P(cx + r * 0.5, cy - r * 0.5), P(cx, cy), P(cx - r * 0.5, cy - r * 0.5)], fill=(226, 150, 255, 255))
    return image


def main():
    picture = art()
    os.makedirs(os.path.join(ROOT, ".github"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "Media"), exist_ok=True)
    gold_frame(picture).resize((400, 400), Image.LANCZOS).convert("RGB").save(os.path.join(ROOT, ".github", "logo.png"), optimize=True)
    # (closer in: the chest larger where the icon is small)
    icon = picture.crop((int(S * 0.05), int(S * 0.05), int(S * 0.95), int(S * 0.95))).resize((S, S), Image.LANCZOS)
    icon_edge(icon)
    # (bottom-left origin, no RLE: the plainest TGA, which the game reads)
    icon.resize((128, 128), Image.LANCZOS).save(os.path.join(ROOT, "Media", "Icon.tga"), compression=None)


if __name__ == "__main__":
    main()
