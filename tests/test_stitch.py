#!/usr/bin/env python3
# tools/stitch_minimap.py: a walk over a known picture, "photographed" as the game would (a screenshot
# with the round minimap in its corner, the player's arrow in its middle, the light changing), comes back
# as that picture. Needs numpy and Pillow; without them there is nothing to test.
#
# usage: python3 tests/test_stitch.py
import contextlib
import io
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "tools"))
try:
    import numpy as np
    from PIL import Image, ImageDraw
    import stitch_minimap as stitch
except ImportError:
    np = None

RADIUS, W, H, SIZE = 40, 800, 450, 150


@unittest.skipIf(np is None, "needs numpy and Pillow")
class Stitch(unittest.TestCase):
    def world(self):
        """rooms and corridors, 2 pixels a yard"""
        rng = np.random.default_rng(4)
        img = Image.new("RGB", (700, 500), (12, 10, 8))
        d = ImageDraw.Draw(img)
        for _ in range(60):
            x, y, w, h = rng.integers(0, 640), rng.integers(0, 440), rng.integers(20, 90), rng.integers(20, 90)
            d.rectangle([int(x), int(y), int(x + w), int(y + h)], fill=tuple(int(v) for v in rng.integers(40, 200, 3)), outline=(230, 220, 190))
        return img

    def test_walk(self):
        wow, world = tempfile.mkdtemp(), self.world()
        os.makedirs(os.path.join(wow, "Screenshots"))
        os.makedirs(os.path.join(wow, "WTF", "Account", "X", "SavedVariables"))
        path = [(150 + 32 * i, 150) for i in range(12)] + [(502, 150 + 32 * i) for i in range(1, 7)]
        rows = []
        for i, (x, y) in enumerate(path):
            at = "122226_1000%02d" % (i * 3)
            r = RADIUS * 2
            mini = world.crop((x - r, y - r, x + r, y + r)).resize((SIZE, SIZE), Image.LANCZOS)
            mini = mini.point(lambda v, k=0.85 + 0.03 * (i % 6): min(255, int(v * k)))
            ImageDraw.Draw(mini).polygon([(75, 68), (80, 82), (70, 82)], fill=(255, 210, 40))
            shot = Image.new("RGB", (W, H), (70, 110, 60))
            mask = Image.new("L", (SIZE, SIZE), 0)
            ImageDraw.Draw(mask).ellipse((0, 0, SIZE - 1, SIZE - 1), fill=255)
            shot.paste(mini, (W - SIZE - 10, 10), mask)
            # (the file is written a second after the shot was asked for)
            shot.save(os.path.join(wow, "Screenshots", "WoWScrnShot_122226_1000%02d.jpg" % (i * 3 + 1)), quality=92)
            rect = [(W - SIZE - 10) / W, 10 / H, (W - 10) / W, (SIZE + 10) / H]
            rows.append('{\n["at"] = "%s",\n["walk"] = 5,\n["rect"] = {\n%s},\n["instance"] = 2994,\n["name"] = "Alcaz \\"Prison\\"",\n'
                        '["radius"] = %d,\n%s},' % (at, "".join("%r, -- [%d]\n" % (v, k) for k, v in enumerate(rect, 1)), RADIUS,
                                                    '["moved"] = 17,\n' if i else ""))
        with open(os.path.join(wow, "WTF", "Account", "X", "SavedVariables", "ChainReactionCompanion.lua"), "w", newline="\n") as f:
            f.write("ChainReactionCompanionDB = {\n}\nChainReactionCompanionMapShots = {\n[\"on\"] = false,\n[\"shots\"] = {\n%s\n},\n}\n" % "\n".join(rows))
        noted = stitch.shots(wow)
        self.assertEqual(len(noted), len(path))
        with contextlib.redirect_stdout(io.StringIO()):
            joined = stitch.walks(wow, noted)
        self.assertEqual([(m, n, len(p)) for m, n, _, p in joined], [(2994, 'Alcaz "Prison"', len(path))])
        for (x, y), (_, px, py) in zip(path, joined[0][3]):
            self.assertLessEqual(max(abs(px - (x - 150)), abs(py - (y - 150))), 6, "where the walk went: %s" % ((x, y),))
        # what the pieces make: the world's picture, the arrows gone from it
        out = np.asarray(stitch.join(joined[0][3]).convert("RGBA"), np.float32)
        r = RADIUS * 2
        real = np.asarray(world, np.float32)[150 - r:150 - r + out.shape[0], 150 - r:150 - r + out.shape[1]]
        out = out[:real.shape[0], :real.shape[1]]
        seen = out[..., 3] > 0
        self.assertGreater(np.corrcoef(out[..., :3].mean(-1)[seen], real.mean(-1)[seen])[0, 1], 0.8)
        if os.environ.get("PREVIEW"):
            stitch.join(joined[0][3]).save(os.environ["PREVIEW"])


if __name__ == "__main__":
    unittest.main()
