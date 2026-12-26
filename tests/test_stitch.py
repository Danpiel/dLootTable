#!/usr/bin/env python3
# tools/stitch_minimap.py: a walk over a known picture, "photographed" as the game would (a screenshot
# with the round minimap in its corner, the player's arrow in its middle, the light changing), comes back
# as that picture; with a combat log of it, at its place in the world. Needs numpy and Pillow; without them there is nothing to test.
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

    def photograph(self, world, path, walk=lambda i: 5):
        """a game's folder with a screenshot and a note of every step"""
        wow = tempfile.mkdtemp()
        os.makedirs(os.path.join(wow, "Screenshots"))
        os.makedirs(os.path.join(wow, "WTF", "Account", "X", "SavedVariables"))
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
            rows.append('{\n["at"] = "%s",\n["walk"] = %d,\n["rect"] = {\n%s},\n["instance"] = 2994,\n["name"] = "Alcaz \\"Prison\\"",\n'
                        '["radius"] = %d,\n%s},' % (at, walk(i), "".join("%r, -- [%d]\n" % (v, k) for k, v in enumerate(rect, 1)), RADIUS,
                                                    '["moved"] = 17,\n' if i and walk(i) == walk(i - 1) else ""))
        with open(os.path.join(wow, "WTF", "Account", "X", "SavedVariables", "ChainReactionCompanion.lua"), "w", newline="\n") as f:
            f.write("ChainReactionCompanionDB = {\n}\nChainReactionCompanionMapShots = {\n[\"on\"] = false,\n[\"shots\"] = {\n%s\n},\n}\n" % "\n".join(rows))
        return wow

    def test_walk(self):
        path = [(150 + 32 * i, 150) for i in range(12)] + [(502, 150 + 32 * i) for i in range(1, 7)]
        world = self.world()
        wow = self.photograph(world, path)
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

    def test_log(self):
        """two walks, a loading screen between them, and the combat log's places of the player: one picture, at
        its place in the world"""
        path = [(150 + 32 * i, 150) for i in range(8)] + [(550, 380 - 32 * i) for i in range(8)]
        world = self.world()
        wow = self.photograph(world, path, lambda i: 5 if i < 8 else 6)
        rng, lines = np.random.default_rng(1), []
        os.makedirs(os.path.join(wow, "Logs"))
        lines.append('12/22/2026 10:00:00.0002  ZONE_CHANGE,2994,"Alcaz \\"Prison\\"",1')
        for i, (x, y) in enumerate(path):
            # (back in after a while: the game logs the map outside, under the instance's name)
            if i == 8:
                lines.append('12/22/2026 10:00:23.0002  ZONE_CHANGE,1,"Tanaris",0')
                lines.append('12/22/2026 10:00:23.5002  ZONE_CHANGE,1,"Alcaz \\"Prison\\"",0')
            # (the world's pixel (0, 0) lies 300 yards east and 1000 yards north of the instance's middle)
            east, south = 300 + x / 2 + rng.uniform(-3, 3), -1000 + y / 2 + rng.uniform(-3, 3)
            t = "12/22/2026 10:00:%02d.4992" % (i * 3)
            who = 'Player-1-0A,"Me-Realm-EU",0x511,0x80000000'
            if i % 3 != 1:
                lines.append('%s  SPELL_CAST_SUCCESS,%s,0000000000000000,nil,0x80000000,0x80000000,768,"Cat Form",0x1,Player-1-0A,'
                             '0000000000000000,2374,4368,563,200,1432,0,0,0,3,0,100,0,%.2f,%.2f,0,4.3185,61' % (t, who, -south, -east))
            # (another player's place, which isn't ours)
            lines.append('%s  SPELL_CAST_SUCCESS,Player-1-0B,"You-Realm-EU",0x514,0x80000000,0000000000000000,nil,0x80000000,0x80000000,'
                         '768,"Cat Form",0x1,Player-1-0B,0000000000000000,1,1,1,1,1,0,0,0,3,0,100,0,5.00,5.00,0,4.3185,61' % t)
        with open(os.path.join(wow, "Logs", "WoWCombatLog-122226_100000.txt"), "w", encoding="utf-8", newline="\n") as f:
            f.write("\n".join(lines) + "\n")
        noted = stitch.shots(wow)
        way = stitch.trail(wow, noted)[2994]
        self.assertEqual(len(way), sum(i % 3 != 1 for i in range(len(path))))
        with contextlib.redirect_stdout(io.StringIO()):
            pieces, shows, who = stitch.placed(wow, noted, way)
        self.assertEqual([s["at"] for s in who], [s["at"] for s in noted])
        self.assertEqual(len(pieces), len(path))
        img, (west, north, east, south) = stitch.page(pieces, shows)
        self.assertAlmostEqual((east - west) / (south - north), 1.5, 2)
        self.assertAlmostEqual((east - west) * stitch.PX, img.size[0], delta=1)
        # the world's picture, looked up at the picture's own rect
        x0, y0 = int(round((west - 300) * 2)), int(round((north + 1000) * 2))
        out = np.asarray(img, np.float32)
        seen = out[..., 3] > 0

        def like(dx, dy):
            real = np.asarray(world.crop((x0 + dx, y0 + dy, x0 + dx + img.size[0], y0 + dy + img.size[1])), np.float32).mean(-1)
            return np.corrcoef(out[..., :3].mean(-1)[seen], real[seen])[0, 1]

        best, dx, dy = max((like(dx, dy), dx, dy) for dx in range(-8, 9) for dy in range(-8, 9))
        self.assertGreater(best, 0.85, "the rooms as they are")
        self.assertLessEqual(max(abs(dx), abs(dy)) / stitch.PX, 2, "yards off its place in the world")
        if os.environ.get("PREVIEW"):
            img.save(os.environ["PREVIEW"])


    def test_blank(self):
        """the game's plain white, where it has no picture, goes; snow stays"""
        rng = np.random.default_rng(2)
        a = np.zeros((400, 700, 3), np.float32)
        a[40:360, 40:300] = (90, 70, 40)
        a[120:200, 100:180] = 255                       # (a hole in the brown room)
        a[215:221, 100:180] = 255                       # (a sliver of it, behind a wall)
        y, x = np.mgrid[:400, :700]
        snow = np.clip(300 - np.hypot(x - 520, y - 200) * 0.6, 0, 255)
        a[40:360, 380:660] = (snow[..., None] + rng.uniform(-2, 0, (400, 700, 1)))[40:360, 380:660]
        a[190:210, 510:530] = (60, 80, 100)             # (a rock in it)
        img, rect = stitch.page([(np.pad(a, ((150, 150), (0, 0), (0, 0))), 350, 350)], {700: np.ones((700, 700), bool)})
        west, north, _, _ = rect

        def there(px, py):
            """whether the picture shows anything at that pixel of the shot"""
            return np.asarray(img)[int(round(py + 150 - north * 2)), int(round(px - west * 2)), 3] > 0

        self.assertFalse(there(140, 160) or there(140, 218) or there(340, 200), "no picture there")
        self.assertTrue(there(70, 70) and there(520, 230) and there(560, 160) and there(520, 200), "the room, the snow, its rock")

    def test_floors(self):
        """a floor's shots by their sub-zone, or by their hour"""
        who = [{"at": "122226_10000%d" % i, "zone": z} for i, z in enumerate(("Caves", "Vault", "Vault", "Yard"))]
        with contextlib.redirect_stdout(io.StringIO()) as said:
            out = stitch.floors("abcd", who, ["Caves, 100001", "Vault"])
        self.assertEqual(out, [("_1", ["a", "b"]), ("_2", ["c"])])
        self.assertIn("Yard, 1 shots", said.getvalue())
        self.assertEqual(stitch.floors("abcd", who, None), [("", "abcd")])

    def test_join(self):
        """a room only some shots show isn't lost to the black of the rest; one shot's dot is"""
        black = np.zeros((60, 60, 3), np.float32)
        room, dot = black.copy(), black.copy()
        room[5:20, 5:20] = 120
        dot[40:50, 40:50] = 200
        shows = {60: np.ones((60, 60), bool)}
        out = np.asarray(stitch.join([(a, 0, 0) for a in (room, room, black, black, black, dot)], shows=shows))
        self.assertEqual((out[12, 12, 0], out[45, 45, 0]), (120, 0))
        # (a hurt player's red screen, where another shot shows the same)
        red = room + np.array([60, 0, 0], np.float32)
        out = np.asarray(stitch.join([(a, 0, 0) for a in (room, red)], shows=shows))
        self.assertEqual(tuple(out[12, 12, :3]), (120, 120, 120))


if __name__ == "__main__":
    unittest.main()
