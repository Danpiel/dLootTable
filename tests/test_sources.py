#!/usr/bin/env python3
# Which client build the data is built from (tools/sources.py newest_build): the newest one wago.tools
# has the tables of, and an error, not an older build, when wago.tools doesn't answer.
#
# usage: python3 tests/test_sources.py
import contextlib
import io
import json
import os
import sys
import tempfile
import unittest
import urllib.error
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "tools"))
import sources  # noqa: E402

NEW, NEWER = "1.60.1.99998", "1.60.1.99999"
TABLE = b"Name_lang,ID,MapID\n" + b'"High Interrogator Gerstahn",227,230\n' * 5
SILENT = TimeoutError("The read operation timed out")


def http_error(code):
    return urllib.error.HTTPError("https://wago.tools/", code, "error", {}, io.BytesIO())


def listing(*builds):
    return json.dumps({sources.PRODUCT: [{"version": b} for b in builds]}).encode()


class NewestBuild(unittest.TestCase):
    def newest(self, builds, tables):
        """newest_build's answer. builds: what the list of builds answers, one try after another (the
        last one again and again); tables: the same for each build's table"""
        self.asked, self.waited = [], []
        answers = {"api/builds": list(builds)}
        answers.update(("build=" + build, list(a)) for build, a in tables.items())

        def urlopen(req, timeout=None):
            self.asked.append(req.full_url)
            queue = next(a for key, a in answers.items() if req.full_url.endswith(key))
            answer = queue.pop(0) if len(queue) > 1 else queue[0]
            if isinstance(answer, Exception):
                raise answer
            return io.BytesIO(answer)

        with tempfile.TemporaryDirectory() as cache, contextlib.redirect_stderr(io.StringIO()), \
                mock.patch("urllib.request.urlopen", urlopen), mock.patch("time.sleep", self.waited.append):
            # (an older run's tables: not an answer when wago.tools gives none)
            os.makedirs(os.path.join(cache, "db2"))
            with open(os.path.join(cache, "db2", "DungeonEncounter-%s.csv" % sources.BUILD), "wb") as f:
                f.write(TABLE)
            return sources.newest_build(cache)

    def test_newest(self):
        self.assertEqual(self.newest([listing(sources.BUILD, NEWER, NEW)], {NEWER: [TABLE]}), NEWER)

    def test_none_newer(self):
        self.assertEqual(self.newest([listing("1.60.1.1", sources.BUILD)], {}), sources.BUILD)

    def test_tables_not_there_yet(self):
        for missing in (http_error(400), http_error(404), b'{"errors":"Table not found."}'):
            self.assertEqual(self.newest([listing(NEW, NEWER)], {NEWER: [missing], NEW: [TABLE]}), NEW)
            self.assertEqual(self.waited, [0.3])  # (the pause after a table, no second try)

    def test_silent_for_a_while(self):
        self.assertEqual(self.newest([SILENT, http_error(503), listing(NEWER)], {NEWER: [SILENT, TABLE]}), NEWER)

    def test_silent(self):
        with self.assertRaisesRegex(SystemExit, "timed out"):
            self.newest([SILENT], {})
        self.assertEqual(len(self.asked), 4)

    def test_tables_silent(self):
        # the newest build's table doesn't come: no reason to take the build before it
        with self.assertRaisesRegex(SystemExit, "timed out"):
            self.newest([listing(NEW, NEWER)], {NEWER: [SILENT], NEW: [TABLE]})

    def test_no_builds_listed(self):
        for answer in (b"{}", listing(), b"<!doctype html>"):
            with self.assertRaises(SystemExit):
                self.newest([answer], {})


class EncounterHeaders(unittest.TestCase):
    def test_hyjal_groups(self):
        att = sources.ATT(".")
        data = """instanceroot(2981, {
            n(TIME_LOST_BATTALION, { crs = {250080, 250081}, groups = {i(278269)} }),
            n(SYLVESTRIS_AND_STORMWRAITH, { crs = {257638}, groups = {i(278272)} }),
            n(COUNCIL_OF_THORNS, { crs = {250082}, groups = {i(278392)} }),
        })"""
        self.assertEqual([(b["enc"], b["npcs"], b["items"]) for b in att._read(data, "raid.lua")],
                         [(3339, [250080, 250081], [278269]), (3340, [257638], [278272]),
                          (3347, [250082], [278392])])
        self.assertEqual(att._read(data.replace("2981", "1234"), "other.lua"), [])


if __name__ == "__main__":
    unittest.main()
